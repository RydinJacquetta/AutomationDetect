//
//  TouchProbe.m
//  AutomationDetect
//
//  Captures per-touch streams (UITouch pointer / HID transducer), enforcing same-timestamp
//  checks strictly within each finger. Writes JSONL, logs via NSLog, and feeds the Touch tab.
//

#import "TouchProbe.h"

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef void *ADHIDRef;
static double (*gGetFloat)(ADHIDRef, uint32_t);
static long (*gGetInt)(ADHIDRef, uint32_t);
static uint32_t (*gGetType)(ADHIDRef);
static CFArrayRef (*gGetChildren)(ADHIDRef);
static uint64_t (*gGetSender)(ADHIDRef);

/// kIOHIDEventTypeDigitizer = 11; field = (type << 16) | index.
/// Index=1 Identity=2 Touch=9 Pressure=10 Major=20 Minor=21 Accuracy=26
static const uint32_t kADDigitizer = 11;
static inline uint32_t ADField(uint32_t index) { return (kADDigitizer << 16) | index; }

static IMP gOrigSendEvent;
/// fingerId -> active frame array for that finger
static NSMutableDictionary<NSString *, NSMutableArray<NSDictionary *> *> *gFingerFrames;
static NSMutableArray<NSString *> *gVerdicts;
static NSMutableArray<NSString *> *gFrameLines;
static NSUInteger gGestureIndex;
static NSFileHandle *gLog;
static NSString *gLastSender;

#pragma mark - Output

static void ADWriteLine(NSDictionary *object) {
  NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
  if (!data || !gLog) { return; }
  [gLog writeData:data];
  [gLog writeData:[@"\n" dataUsingEncoding:NSUTF8StringEncoding]];
}

static void ADOpenLog(BOOL truncate) {
  NSString *path = [ADTouchProbe logPath];
  if (truncate || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
    [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
  }
  [gLog closeFile];
  gLog = [NSFileHandle fileHandleForWritingAtPath:path];
  [gLog seekToEndOfFile];
}

static NSUInteger gLineSerial;
static void ADPushFrameLine(NSString *line) {
  [gFrameLines insertObject:[NSString stringWithFormat:@"%06lu|%@", (unsigned long)++gLineSerial, line] atIndex:0];
  while (gFrameLines.count > 120) { [gFrameLines removeLastObject]; }
  NSLog(@"[TouchProbe] %@", line);
}

#pragma mark - Device Parameters

static double ADRadiusUnitPoints(void) {
  UIScreen *screen = UIScreen.mainScreen;
  SEL selector = NSSelectorFromString(@"_pointsPerInch");
  if (![screen respondsToSelector:selector]) { return 0; }
  double ppi = ((double (*)(id, SEL))objc_msgSend)(screen, selector);
  return ppi > 0 ? ppi / 25.4 : 0;
}

static BOOL ADSupportsForceTouch(void) {
  return UIScreen.mainScreen.traitCollection.forceTouchCapability ==
         UIForceTouchCapabilityAvailable;
}

static NSString *ADPhaseName(NSInteger phase) {
  switch (phase) {
    case UITouchPhaseBegan: return @"按下";
    case UITouchPhaseMoved: return @"移动";
    case UITouchPhaseStationary: return @"静止";
    case UITouchPhaseEnded: return @"抬手(半径归0)";
    case UITouchPhaseCancelled: return @"取消";
    default: return [NSString stringWithFormat:@"%ld", (long)phase];
  }
}

#pragma mark - HID

/// Extracts digitizer child events from a parent HID event; falls back to the parent if it is a digitizer.
static NSArray *ADDigitizerChildren(ADHIDRef hid) {
  if (!hid || !gGetType) { return @[]; }
  NSMutableArray *out = [NSMutableArray array];
  CFArrayRef children = gGetChildren ? gGetChildren(hid) : NULL;
  if (children) {
    for (CFIndex i = 0; i < CFArrayGetCount(children); i++) {
      ADHIDRef child = (ADHIDRef)CFArrayGetValueAtIndex(children, i);
      if (child && gGetType(child) == kADDigitizer) { [out addObject:[NSValue valueWithPointer:child]]; }
    }
  }
  if (out.count == 0 && gGetType(hid) == kADDigitizer) {
    [out addObject:[NSValue valueWithPointer:hid]];
  }
  return out;
}

/// Matches each UITouch to its nearest digitizer sub-event by screen coordinates (multi-touch safe).
static ADHIDRef ADMatchDigitizer(ADHIDRef hid, CGPoint point, CGSize screen) {
  NSArray *children = ADDigitizerChildren(hid);
  if (children.count == 0) { return NULL; }
  if (children.count == 1) { return [children[0] pointerValue]; }
  // HID child events typically use normalized 0..1 coordinates on fields 0/1 (DigitizerX/Y);
  // direct Identity/Index pairing to UITouch is unreliable, so match geometrically in screen space.
  ADHIDRef best = [children[0] pointerValue];
  double bestD = DBL_MAX;
  for (NSValue *v in children) {
    ADHIDRef child = v.pointerValue;
    if (!gGetFloat) { break; }
    double nx = gGetFloat(child, ADField(0));  // DigitizerX
    double ny = gGetFloat(child, ADField(1));  // DigitizerY
    // Normalized 0..1 coordinates (with edge margin); otherwise treat directly as points.
    double hx = nx, hy = ny;
    if (nx >= 0 && nx <= 1.5 && ny >= 0 && ny <= 1.5 && screen.width > 0) {
      hx = nx * screen.width;
      hy = ny * screen.height;
    }
    double d = hypot(hx - point.x, hy - point.y);
    if (d < bestD) { bestD = d; best = child; }
  }
  return best;
}

static NSDictionary *ADHIDInfoForTouch(UIEvent *event, UITouch *touch) {
  SEL hidSelector = NSSelectorFromString(@"_hidEvent");
  if (!gGetType || ![event respondsToSelector:hidSelector]) { return @{}; }
  ADHIDRef hid = ((ADHIDRef (*)(id, SEL))objc_msgSend)(event, hidSelector);
  if (!hid) { return @{}; }
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if (gGetSender) { info[@"sender"] = [NSString stringWithFormat:@"0x%llx", gGetSender(hid)]; }
  CGPoint point = [touch preciseLocationInView:nil];
  CGSize screen = UIScreen.mainScreen.bounds.size;
  ADHIDRef digitizer = ADMatchDigitizer(hid, point, screen);
  if (digitizer) {
    info[@"hMaj"] = @(gGetFloat(digitizer, ADField(20)));
    info[@"hMin"] = @(gGetFloat(digitizer, ADField(21)));
    info[@"hAcc"] = @(gGetFloat(digitizer, ADField(26)));
    info[@"hPress"] = @(gGetFloat(digitizer, ADField(10)));
    info[@"hTouch"] = @(gGetInt(digitizer, ADField(9)));
    if (gGetInt) {
      info[@"hIdx"] = @(gGetInt(digitizer, ADField(5)));  // Transducer index
      info[@"hId"] = @(gGetInt(digitizer, ADField(6)));  // Transducer identity
    }
  }
  return info;
}

#pragma mark - Verdict (Single-Finger Trajectory)

static double ADStd(NSArray<NSNumber *> *values) {
  if (values.count < 2) { return 0; }
  double sum = 0;
  for (NSNumber *v in values) { sum += v.doubleValue; }
  double mean = sum / values.count, acc = 0;
  for (NSNumber *v in values) { acc += pow(v.doubleValue - mean, 2); }
  return sqrt(acc / values.count);
}

static void ADFinishFingerGesture(NSString *fingerId, NSMutableArray<NSDictionary *> *frames) {
  if (frames.count == 0) { return; }
  NSArray<NSDictionary *> *snapshot = [frames copy];
  [frames removeAllObjects];
  const NSUInteger gestureId = gGestureIndex++;
  const double unit = ADRadiusUnitPoints();
  const BOOL forceTouch = ADSupportsForceTouch();
  NSDictionary *first = snapshot.firstObject, *last = snapshot.lastObject;
  NSMutableArray<NSDictionary *> *down = [NSMutableArray array];
  for (NSDictionary *f in snapshot) {
    NSInteger ph = [f[@"ph"] integerValue];
    if (ph != UITouchPhaseEnded && ph != UITouchPhaseCancelled) { [down addObject:f]; }
  }
  const BOOL lifted = [last[@"ph"] integerValue] == UITouchPhaseEnded;
  const double dx = [last[@"x"] doubleValue] - [first[@"x"] doubleValue];
  const double dy = [last[@"y"] doubleValue] - [first[@"y"] doubleValue];
  const double length = hypot(dx, dy);
  const double duration = [last[@"ts"] doubleValue] - [first[@"ts"] doubleValue];
  const BOOL isSwipe = length >= 30;

  NSMutableArray<NSString *> *rules = [NSMutableArray array];
  NSMutableArray<NSString *> *infos = [NSMutableArray array];

  NSMutableArray<NSNumber *> *tiers = [NSMutableArray array];
  NSMutableArray<NSNumber *> *tierInts = [NSMutableArray array];
  NSUInteger offGrid = 0, tierChanges = 0;
  for (NSDictionary *f in down) {
    double maj = [f[@"maj"] doubleValue];
    double tier = unit > 0 ? maj / unit : 0;
    [tiers addObject:@(round(tier * 100) / 100)];
    [tierInts addObject:@(lround(tier))];
    if (maj <= 0 || (unit > 0 && fabs(tier - round(tier)) > 0.03)) { offGrid += 1; }
  }
  for (NSUInteger i = 1; i < tiers.count; i++) {
    if (fabs(tiers[i].doubleValue - tiers[i - 1].doubleValue) > 0.01) { tierChanges += 1; }
  }
  const double tierChangeRate = tiers.count > 1 ? (double)tierChanges / (tiers.count - 1) : 0;
  if (offGrid > 0) { [infos addObject:[NSString stringWithFormat:@"半径非整档或为0(%lu帧)", (unsigned long)offGrid]]; }
  if (tiers.count >= 5 && tierChangeRate > 0.3) { [rules addObject:[NSString stringWithFormat:@"半径逐帧乱跳(变档率%.0f%%)", tierChangeRate * 100]]; }
  if (lifted && [last[@"maj"] doubleValue] != 0) { [rules addObject:@"抬手帧半径未归0"]; }

  NSMutableSet<NSNumber *> *tols = [NSMutableSet set];
  for (NSDictionary *f in down) { [tols addObject:@(round([f[@"tol"] doubleValue] * 1000) / 1000)]; }
  if (tols.count > 1) { [rules addObject:@"容差手势内变化"]; }
  if (lifted && [last[@"tol"] doubleValue] == 0 && [first[@"tol"] doubleValue] != 0) { [rules addObject:@"抬手帧容差被清零"]; }

  double maxForce = 0, maxPressure = 0;
  NSMutableArray<NSNumber *> *pressureSeq = [NSMutableArray array];
  NSMutableSet<NSNumber *> *pressureSet = [NSMutableSet set];
  for (NSDictionary *f in down) {
    maxForce = MAX(maxForce, [f[@"f"] doubleValue]);
    double p = [f[@"pr"] doubleValue];
    maxPressure = MAX(maxPressure, p);
    [pressureSeq addObject:@(p)];
    [pressureSet addObject:@(p)];
  }
  if (forceTouch) {
    if (maxForce == 0) { [infos addObject:@"3D Touch 机型但 force 全为 0"]; }
    if (down.count >= 4 && pressureSet.count == 1 && maxPressure > 0) { [rules addObject:@"压力整段恒定"]; }
  } else if (maxForce != 0 || maxPressure != 0) {
    [rules addObject:[NSString stringWithFormat:@"非3D Touch却有压力(force %.2f, _pressure %.0f)", maxForce, maxPressure]];
  }

  // Duplicate-timestamp check: compare strictly within the same finger stream.
  NSMutableArray<NSNumber *> *intervals = [NSMutableArray array];
  NSUInteger zeroIntervals = 0;
  for (NSUInteger i = 1; i < snapshot.count; i++) {
    double dt = ([snapshot[i][@"ts"] doubleValue] - [snapshot[i - 1][@"ts"] doubleValue]) * 1000;
    if (dt <= 0.0001) { zeroIntervals += 1; } else { [intervals addObject:@(dt)]; }
  }
  if (zeroIntervals > 0) {
    [rules addObject:[NSString stringWithFormat:@"同指同时间戳重复帧%lu个", (unsigned long)zeroIntervals]];
  }

  NSUInteger stillFrames = 0;
  for (NSUInteger i = 1; i < down.count; i++) {
    if ([down[i][@"x"] doubleValue] == [down[i - 1][@"x"] doubleValue] &&
        [down[i][@"y"] doubleValue] == [down[i - 1][@"y"] doubleValue]) { stillFrames += 1; }
  }

  NSMutableArray<NSNumber *> *speeds = [NSMutableArray array];
  double lateralMax = 0, profile[5] = {0};
  if (isSwipe) {
    const double ux = dx / length, uy = dy / length;
    for (NSDictionary *f in snapshot) {
      double lx = [f[@"x"] doubleValue] - [first[@"x"] doubleValue];
      double ly = [f[@"y"] doubleValue] - [first[@"y"] doubleValue];
      double lateral = -lx * uy + ly * ux;
      if (fabs(lateral) > fabs(lateralMax)) { lateralMax = lateral; }
    }
    for (NSUInteger i = 1; i < snapshot.count; i++) {
      double dt = [snapshot[i][@"ts"] doubleValue] - [snapshot[i - 1][@"ts"] doubleValue];
      if (dt <= 0) { continue; }
      [speeds addObject:@(hypot([snapshot[i][@"x"] doubleValue] - [snapshot[i - 1][@"x"] doubleValue],
                                [snapshot[i][@"y"] doubleValue] - [snapshot[i - 1][@"y"] doubleValue]) / dt)];
    }
    NSUInteger n = speeds.count, bin = MAX((NSUInteger)1, n / 5);
    for (NSUInteger b = 0; b < 5 && n >= 5; b++) {
      double sum = 0; NSUInteger count = 0;
      for (NSUInteger i = b * bin; i < MIN(n, (b + 1) * bin); i++) { sum += speeds[i].doubleValue; count += 1; }
      profile[b] = count ? sum / count : 0;
    }
    double mid = MAX(profile[1], MAX(profile[2], profile[3]));
    double mean = 0;
    for (NSNumber *s in speeds) { mean += s.doubleValue; }
    mean = n ? mean / n : 0;
    if (n >= 5 && mean > 0 && ADStd(speeds) / mean < 0.15) { [rules addObject:@"匀速直线(速度变异<15%)"]; }
    if (n >= 5 && !(mid > profile[0] * 1.2)) { [rules addObject:@"起步不加速(中段不快于起段)"]; }
    if (n >= 5 && !(mid > profile[4] * 1.2)) { [infos addObject:@"收尾未减速(甩动抬手也会如此)"]; }
    if (fabs(lateralMax) / length < 0.005) { [rules addObject:@"轨迹无横偏(<0.5%)"]; }
  }

  NSString *sender = first[@"sender"];
  if (sender.length && gLastSender.length && ![sender isEqualToString:gLastSender]) {
    [rules addObject:[NSString stringWithFormat:@"HID senderID 与上一手势不同(%@→%@)", gLastSender, sender]];
  }
  if (sender.length) { gLastSender = sender; }

  NSString *tierSeq = [[tierInts valueForKey:@"stringValue"] componentsJoinedByString:@""];

  // Cross-gesture diversity (calibrated against 285 human gestures on reference hardware:
  // ~77% start on tier 6, ~17% transition tiers mid-gesture; consecutive >=4-frame tier sequences rarely repeat).
  static NSMutableArray<NSDictionary *> *gHistory;
  if (!gHistory) { gHistory = [NSMutableArray array]; }
  if (tierInts.count > 0) {
    [gHistory addObject:@{ @"start" : tierInts[0], @"changes" : @(tierChanges), @"n" : @(tierInts.count),
                           @"seq" : tierSeq ?: @"", @"pr" : [[pressureSeq valueForKey:@"stringValue"] componentsJoinedByString:@"/"] }];
    while (gHistory.count > 30) { [gHistory removeObjectAtIndex:0]; }
  }
  if (gHistory.count >= 20) {
    NSArray *recent = [gHistory subarrayWithRange:NSMakeRange(gHistory.count - 20, 20)];
    NSSet *starts = [NSSet setWithArray:[recent valueForKey:@"start"]];
    if (starts.count == 1) { [rules addObject:[NSString stringWithFormat:@"近20手势起手档位全为%@(真手约0.5%%)", starts.anyObject]]; }
  }
  {
    NSUInteger multi = 0, changed = 0;
    for (NSDictionary *h in gHistory) {
      if ([h[@"n"] unsignedIntegerValue] >= 3) { multi += 1; if ([h[@"changes"] unsignedIntegerValue] > 0) { changed += 1; } }
    }
    if (multi >= 25 && changed == 0) { [rules addObject:[NSString stringWithFormat:@"近%lu个多帧手势无一变档(真手约17%%有)", (unsigned long)multi]]; }
  }
  if (gHistory.count >= 4 && tierInts.count >= 4) {
    BOOL same = YES;
    for (NSUInteger i = gHistory.count - 4; i < gHistory.count; i++) {
      if (![gHistory[i][@"seq"] isEqualToString:tierSeq] ) { same = NO; break; }
    }
    if (same) { [rules addObject:@"连续4手势档位序列完全相同"]; }
  }
  if (forceTouch && gHistory.count >= 2 && pressureSeq.count >= 3 &&
      [gHistory[gHistory.count - 2][@"pr"] isEqualToString:gHistory.lastObject[@"pr"]]) {
    [rules addObject:@"与上一手势压力序列完全相同"];
  }
  NSMutableArray *prShort = [NSMutableArray array];
  for (NSNumber *p in pressureSeq) { [prShort addObject:[NSString stringWithFormat:@"%.0f", p.doubleValue]]; }
  NSString *prSeq = [prShort componentsJoinedByString:@"/"];

  NSString *verdict = rules.count == 0 ? @"真人" : @"疑似自动化";
  NSDictionary *gesture = @{
    @"type" : @"gesture",
    @"g" : @(gestureId),
    @"finger" : fingerId,
    @"kind" : isSwipe ? @"swipe" : (duration > 0.5 ? @"longpress" : @"tap"),
    @"verdict" : verdict,
    @"rules" : rules,
    @"infos" : infos,
    @"frames" : @(snapshot.count),
    @"durMs" : @(duration * 1000),
    @"lengthPt" : @(length),
    @"lateralPt" : @(lateralMax),
    @"lateralPct" : @(length > 0 ? fabs(lateralMax) / length * 100 : 0),
    @"speedProfile" : @[ @(profile[0]), @(profile[1]), @(profile[2]), @(profile[3]), @(profile[4]) ],
    @"intervalsMs" : intervals,
    @"zeroIntervals" : @(zeroIntervals),
    @"tiers" : tiers,
    @"tierSeq" : tierSeq ?: @"",
    @"tierChangeRate" : @(tierChangeRate),
    @"unitPt" : @(unit),
    @"tolerances" : tols.allObjects,
    @"liftMaj" : last[@"maj"] ?: @0,
    @"liftTol" : last[@"tol"] ?: @0,
    @"forceTouch" : @(forceTouch),
    @"maxForce" : @(maxForce),
    @"pressures" : pressureSeq,
    @"pressureSeq" : prSeq ?: @"",
    @"liftPressure" : last[@"pr"] ?: @0,
    @"maxPossibleForce" : last[@"mf"] ?: @0,
    @"sender" : first[@"sender"] ?: @"",
    @"stillFrames" : @(stillFrames),
  };
  ADWriteLine(gesture);
  NSString *line = [NSString stringWithFormat:
      @"手势#%lu 手指%@ 类型=%@ 判定=%@ 帧数=%lu 时长=%.0fms 档位序列=%@ 压力序列=%@ 发送设备ID=%@ 原因=%@",
      (unsigned long)gestureId, fingerId, ([gesture[@"kind"] isEqual:@"swipe"] ? @"滑动" : [gesture[@"kind"] isEqual:@"tap"] ? @"点击" : @"长按"), verdict,
      (unsigned long)snapshot.count, duration * 1000,
      tierSeq ?: @"-", prSeq.length ? prSeq : @"-",
      first[@"sender"] ?: @"-",
      rules.count ? [rules componentsJoinedByString:@"；"] : @"无"];
  [gVerdicts insertObject:[NSString stringWithFormat:@"%06lu|%@", (unsigned long)++gLineSerial, line] atIndex:0];
  while (gVerdicts.count > 60) { [gVerdicts removeLastObject]; }
  ADPushFrameLine([NSString stringWithFormat:@"── %@", line]);
}

#pragma mark - Capture

static NSString *ADFingerId(UITouch *touch, NSDictionary *hid) {
  // The UITouch pointer stays unique and stable for the lifetime of a touch; HID Index/Identity are recorded as metadata.
  (void)hid;
  return [NSString stringWithFormat:@"%lx", (unsigned long)(((uintptr_t)(__bridge void *)touch) & 0xfffff)];
}

static void ADRecordTouch(UIEvent *event, UITouch *touch) {
  NSDictionary *hid = ADHIDInfoForTouch(event, touch);
  NSString *fingerId = ADFingerId(touch, hid);
  NSMutableArray *frames = gFingerFrames[fingerId];
  if (!frames) {
    frames = [NSMutableArray array];
    gFingerFrames[fingerId] = frames;
  }
  if (touch.phase == UITouchPhaseBegan && frames.count > 0) {
    ADFinishFingerGesture(fingerId, frames);
  }

  SEL pressureSelector = NSSelectorFromString(@"_pressure");
  double pressure = [touch respondsToSelector:pressureSelector]
                        ? ((double (*)(id, SEL))objc_msgSend)(touch, pressureSelector)
                        : -1;
  double minor = 0;
  @try {
    id m = [touch valueForKey:@"minorRadius"];
    if (m) { minor = [m doubleValue]; }
  } @catch (__unused NSException *e) {
  }
  if (minor <= 0 && hid[@"hMin"] && touch.majorRadius > 0 &&
      [hid[@"hMaj"] doubleValue] > 0) {
    // HID minor radius is often normalized; estimate point scale via the hMaj/majorRadius ratio while keeping raw hMin.
    minor = touch.majorRadius * ([hid[@"hMin"] doubleValue] / [hid[@"hMaj"] doubleValue]);
  }
  CGPoint point = [touch preciseLocationInView:nil];
  const double unit = ADRadiusUnitPoints();
  const double tier = unit > 0 ? touch.majorRadius / unit : 0;
  NSMutableDictionary *frame = [@{
    @"type" : @"frame",
    @"g" : @(gGestureIndex),
    @"finger" : fingerId,
    @"ph" : @(touch.phase),
    @"ts" : @(touch.timestamp),
    @"x" : @(point.x),
    @"y" : @(point.y),
    @"maj" : @(touch.majorRadius),
    @"min" : @(minor),
    @"tier" : @(round(tier * 100) / 100),
    @"tol" : @(touch.majorRadiusTolerance),
    @"f" : @(touch.force),
    @"mf" : @(touch.maximumPossibleForce),
    @"pr" : @(pressure),
    @"n" : @(event.allTouches.count),
  } mutableCopy];
  [frame addEntriesFromDictionary:hid];
  [frames addObject:frame];
  ADWriteLine(frame);

  NSString *line = [NSString stringWithFormat:
      @"手指%@ 阶段=%@ 时间戳=%.4f 坐标X=%.1f 坐标Y=%.1f 长半径=%.2f 短半径=%.2f 档位=%.2f 容差=%.3f "
       "压力=%.3f 最大压力=%.3f 内部压力=%.1f HID半径=%.4f HID短半径=%.4f HID压力=%.1f 发送设备ID=%@",
      fingerId, ADPhaseName(touch.phase), touch.timestamp, point.x, point.y,
      touch.majorRadius, minor, tier, touch.majorRadiusTolerance,
      touch.force, touch.maximumPossibleForce, pressure,
      [hid[@"hMaj"] doubleValue], [hid[@"hMin"] doubleValue],
      [hid[@"hPress"] doubleValue], hid[@"sender"] ?: @"-"];
  ADPushFrameLine(line);

  if (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) {
    ADFinishFingerGesture(fingerId, frames);
    [gFingerFrames removeObjectForKey:fingerId];
  }
}

static void ADRecordEvent(UIEvent *event) {
  if (event.type != UIEventTypeTouches) { return; }
  // Track each touch contact independently so simultaneous multi-touch frames are all recorded.
  for (UITouch *touch in event.allTouches) {
    // Stationary touches also appear in allTouches; skip them to avoid noise while keeping Began/Moved/Ended/Cancelled.
    if (touch.phase == UITouchPhaseStationary) { continue; }
    ADRecordTouch(event, touch);
  }
}

static void ADSendEvent(id self, SEL _cmd, UIEvent *event) {
  @try {
    ADRecordEvent(event);
  } @catch (__unused NSException *exception) {
  }
  ((void (*)(id, SEL, UIEvent *))gOrigSendEvent)(self, _cmd, event);
}

#pragma mark - Public API

@implementation ADTouchProbe

+ (void)install {
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    gGetFloat = dlsym(iokit, "IOHIDEventGetFloatValue");
    gGetInt = dlsym(iokit, "IOHIDEventGetIntegerValue");
    gGetType = dlsym(iokit, "IOHIDEventGetType");
    gGetChildren = dlsym(iokit, "IOHIDEventGetChildren");
    gGetSender = dlsym(iokit, "IOHIDEventGetSenderID");
    gFingerFrames = [NSMutableDictionary dictionary];
    gVerdicts = [NSMutableArray array];
    gFrameLines = [NSMutableArray array];
    ADOpenLog(NO);
    Method method = class_getInstanceMethod(UIApplication.class, @selector(sendEvent:));
    gOrigSendEvent = method_setImplementation(method, (IMP)ADSendEvent);
  });
}

+ (NSArray<NSString *> *)recentVerdicts {
  return [gVerdicts copy] ?: @[];
}

+ (NSArray<NSString *> *)recentFrameLines {
  return [gFrameLines copy] ?: @[];
}

+ (NSString *)logPath {
  NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
  return [documents stringByAppendingPathComponent:@"touchprobe.jsonl"];
}

+ (void)reset {
  [gFingerFrames removeAllObjects];
  [gVerdicts removeAllObjects];
  [gFrameLines removeAllObjects];
  gGestureIndex = 0;
  gLastSender = nil;
  ADOpenLog(YES);
}

@end
