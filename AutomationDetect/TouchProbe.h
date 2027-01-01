//
//  TouchProbe.h
//  AutomationDetect
//
//  Captures per-frame UITouch and IOHIDEvent data per finger stream and classifies "Human" vs. "Suspected Automation".
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ADTouchProbe : NSObject
/// Installs the `-[UIApplication sendEvent:]` hook; call once at launch.
+ (void)install;
/// Recent gesture verdicts (newest first, up to 60 entries).
+ (NSArray<NSString *> *)recentVerdicts;
/// Recent formatted frame log lines (newest first, up to 120 entries).
+ (NSArray<NSString *> *)recentFrameLines;
/// Path to the JSONL log file at `Documents/touchprobe.jsonl`.
+ (NSString *)logPath;
/// Clears captured logs, frame buffers, and gesture verdicts.
+ (void)reset;
@end

NS_ASSUME_NONNULL_END
