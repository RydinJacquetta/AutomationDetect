//
//  JailbreakDetection.swift
//  AutomationDetect
//
//  Jailbreak probes: SYS_access, SYS_stat64, SYS_sysctl, SYS_getppid.
//

import Darwin
import Foundation

private func errnoLabel(_ code: Int32) -> String {
  switch code {
  case 0: return "OK"
  case ENOENT: return "ENOENT"
  case EPERM: return "EPERM"
  case EACCES: return "EACCES"
  default: return String(cString: strerror(code))
  }
}

// MARK: - Models

struct JailbreakPathResult: Identifiable, Hashable {
  let path: String
  /// libc `access(3)` — can be hooked by RootHide `_access`.
  let libcReturn: Int32
  let libcErrno: Int32
  /// `SYS_access` — direct and indirect svc, folded like the path loop.
  let syscallCode: Int32
  /// `SYS_stat64` — same ENOENT rule as SYS_access.
  let stat64Code: Int32
  let libcStatReturn: Int32
  let libcStatErrno: Int32
  let fileExists: Bool
  let libcDetected: Bool
  let syscallDetected: Bool
  let libcStatDetected: Bool
  let stat64Detected: Bool

  var id: String { path }

  var detected: Bool { syscallDetected || stat64Detected }

  var roothideMismatch: Bool {
    libcDetected != syscallDetected || libcStatDetected != stat64Detected
  }

  var libcDescription: String { codeDescription(libcReturn, libcErrno) }
  var syscallDescription: String { codeDescription(syscallCode, 0) }
  var stat64Description: String { codeDescription(stat64Code, 0) }
  var libcStatDescription: String { codeDescription(libcStatReturn, libcStatErrno) }

  private func codeDescription(_ ret: Int32, _ err: Int32) -> String {
    if ret == 0 { return "0 (ok)" }
    if ret < 0 { return "\(err) (\(errnoLabel(err)))" }
    return "\(ret) (\(errnoLabel(ret)))"
  }
}

struct JailbreakSysctlResult: Identifiable, Hashable {
  let name: String
  let mibDescription: String
  let sysctlReturn: Int32
  let errnoValue: Int32
  let payloadPreview: String
  /// True only when a readable boot-arg string contains a known marker.
  let detected: Bool
  let rawReturn: Int32
  let rawFailed: Bool
  let hookMismatch: Bool
  let resolved: Bool

  var id: String { name }

  var readable: Bool { resolved && (sysctlReturn == 0 || !rawFailed) }

  var libcDescription: String {
    if !resolved { return "lookup \(errnoValue) (\(errnoLabel(errnoValue)))" }
    if sysctlReturn == 0 { return "0 (ok)" }
    return "\(errnoValue) (\(errnoLabel(errnoValue)))"
  }

  var rawDescription: String {
    if !resolved { return "—" }
    if !rawFailed { return "0 (ok)" }
    return "\(rawReturn) (\(errnoLabel(rawReturn)))"
  }
}

struct JailbreakPtraceResult: Hashable {
  let pTraced: Bool
  let sysctlReturn: Int32
  let rawTraced: Bool
  let rawReturn: Int32
  let rawFailed: Bool
  let detected: Bool
  let hookMismatch: Bool

  var rawChip: String {
    if rawFailed { return "\(rawReturn) \(errnoLabel(rawReturn))" }
    return ""
  }
}

struct JailbreakGetppidResult: Hashable {
  let libcParent: Int32
  let directValue: Int32
  let directOK: Bool
  let indirectValue: Int32
  let indirectOK: Bool
  let detected: Bool
  let hookMismatch: Bool
  /// Simulator processes are not children of pid 1. That alone is not a hit.
  let simulatorSuppressed: Bool

  var syscallParent: Int32 {
    if directOK { return directValue }
    if indirectOK { return indirectValue }
    return directValue
  }
}

struct JailbreakDetectionReport: Hashable {
  let paths: [JailbreakPathResult]
  let sysctlBootargs: JailbreakSysctlResult
  let ptrace: JailbreakPtraceResult
  let getppid: JailbreakGetppidResult
  let scannedAt: Date

  var pathHitCount: Int { paths.filter(\.syscallDetected).count }
  var stat64HitCount: Int { paths.filter(\.stat64Detected).count }
  var anyPathHitCount: Int { paths.filter { $0.syscallDetected || $0.stat64Detected }.count }
  var roothideMismatchCount: Int {
    paths.filter(\.roothideMismatch).count
      + (sysctlBootargs.hookMismatch ? 1 : 0)
      + (ptrace.hookMismatch ? 1 : 0)
      + (getppid.hookMismatch ? 1 : 0)
  }

  var signalsDetected: Bool {
    pathHitCount > 0
      || stat64HitCount > 0
      || ptrace.detected
      || ptrace.hookMismatch
      || getppid.detected
      || sysctlBootargs.detected
      || sysctlBootargs.hookMismatch
  }
}

// MARK: - Engine

/// File/syscall probes; keep off the main actor (project default is MainActor).
enum JailbreakDetection: Sendable {
  /// Paths frequently used by commercial jailbreak SDKs (file probe lists).
  nonisolated static let probePaths: [String] = [
    "/usr/bin/ssh",
    "/private/var/lib/apt",
    "/private/etc/apt",
    "/private/etc/ssh/sshd_config",
    "/var/cache/apt",
    "/var/lib/apt",
    "/Library/MobileSubstrate",
    "/bin/bash",
    "/bin/sh",
    "/usr/sbin/sshd",
    "/usr/libexec/ssh-keysign",
    "/etc/apt",
    "/etc/ssh/sshd_config",
    "/var/binpack",
    "/var/mobile/Serotonin.jp2",
    "/var/jb",
    "/var/mobile/Library/HTTPStorages/com.opa334.Dopamine",
    "/var/mobile/Library/HTTPStorages/org.coolstar.SileoStore",
  ]

  private nonisolated static let bootargMarkers = [
    "amfi_get_out_of_my_way",
    "cs_enforcement_disable",
    "pe_i_can_has_debugger",
    "rd=md0",
    "wdt=-1",
  ]

  nonisolated static func run() -> JailbreakDetectionReport {
    var pathResults: [JailbreakPathResult] = []
    pathResults.reserveCapacity(probePaths.count)
    for path in probePaths {
      pathResults.append(probePath(path: path))
    }
    return JailbreakDetectionReport(
      paths: pathResults,
      sysctlBootargs: probeKernBootargs(),
      ptrace: probePTraced(),
      getppid: probeGetppid(),
      scannedAt: Date()
    )
  }

  nonisolated private static func probePath(path: String) -> JailbreakPathResult {
    let exists = FileManager.default.fileExists(atPath: path)
    errno = 0
    let libcRet = access(path, F_OK)
    let libcErr = errno

    let statCode = path.withCString { jb_libc_stat($0) }

    let (accessDirect, accessIndirect, statDirect, statIndirect) = path.withCString {
      pointer -> (Int32, Int32, jb_svc_result, jb_svc_result) in
      (
        jb_sys_access_f_ok(pointer),
        jb_sys_access_indirect(pointer),
        jb_sys_stat64(pointer),
        jb_sys_stat64_indirect(pointer)
      )
    }
    // Both direct and indirect calls must come back ENOENT. Either other value is a hit.
    let syscallCode = accessDirect != ENOENT ? accessDirect : accessIndirect
    let statDirectMissing = rawMissing(statDirect)
    let statIndirectMissing = rawMissing(statIndirect)
    let stat64Code = statDirectMissing ? rawCode(statIndirect) : rawCode(statDirect)
    return JailbreakPathResult(
      path: path,
      libcReturn: libcRet,
      libcErrno: libcErr,
      syscallCode: syscallCode,
      stat64Code: stat64Code,
      libcStatReturn: statCode == 0 ? 0 : -1,
      libcStatErrno: statCode,
      fileExists: exists,
      libcDetected: indicatesJailbreak(accessReturn: libcRet, errnoValue: libcErr),
      syscallDetected: accessDirect != ENOENT || accessIndirect != ENOENT,
      libcStatDetected: statCode != ENOENT,
      stat64Detected: !statDirectMissing || !statIndirectMissing
    )
  }

  /// libc access: return 0 or errno after `-1`.
  nonisolated static func indicatesJailbreak(accessReturn ret: Int32, errnoValue err: Int32) -> Bool {
    if ret == 0 { return true }
    return err != ENOENT
  }

  /// Raw SYS_access result in x0 style: 0 ok, 2 ENOENT, else hit.
  nonisolated static func indicatesJailbreakFromSyscallCode(_ code: Int32) -> Bool {
    code != ENOENT
  }

  nonisolated private static func rawMissing(_ result: jb_svc_result) -> Bool {
    result.carry != 0 && result.value == Int64(ENOENT)
  }

  nonisolated private static func rawCode(_ result: jb_svc_result) -> Int32 {
    Int32(truncatingIfNeeded: result.value)
  }

  nonisolated private static func probeKernBootargs() -> JailbreakSysctlResult {
    let lookup = resolveBootargsMIB()
    guard lookup.ok else {
      return JailbreakSysctlResult(
        name: "kern.bootargs",
        mibDescription: "unresolved",
        sysctlReturn: -1,
        errnoValue: lookup.errno,
        payloadPreview: "",
        detected: false,
        rawReturn: -1,
        rawFailed: true,
        hookMismatch: false,
        resolved: false
      )
    }

    // kern.bootargs is registered with OID_AUTO. 49 is KERN_PROCARGS2 in the
    // current SDK, so the node has to be resolved by name before SYS_sysctl.
    let libc = libcSysctlText(mib: lookup.mib)
    let direct = rawSysctlText(mib: lookup.mib, indirect: false)
    let indirect = rawSysctlText(mib: lookup.mib, indirect: true)
    let detected = [libc, direct, indirect].contains { $0.ok && hasBootargMarker($0.text) }
    let hookMismatch = bootargsDisagree(libc, direct) || bootargsDisagree(direct, indirect)
    let preview = [direct, indirect, libc].first { $0.ok && !$0.text.isEmpty }?.text ?? ""
    return JailbreakSysctlResult(
      name: "kern.bootargs",
      mibDescription: lookup.mib.map(String.init).joined(separator: ","),
      sysctlReturn: libc.ok ? 0 : -1,
      errnoValue: libc.code,
      payloadPreview: String(preview.prefix(160)),
      detected: detected,
      rawReturn: direct.ok ? 0 : direct.code,
      rawFailed: !direct.ok,
      hookMismatch: hookMismatch,
      resolved: true
    )
  }

  nonisolated private static func probePTraced() -> JailbreakPtraceResult {
    let libc = libcTrace()
    let direct = rawTrace(indirect: false)
    let indirect = rawTrace(indirect: true)
    let shown = direct.ok ? direct : indirect
    let detected = libc.traced || direct.traced || indirect.traced
    let hookMismatch = traceDisagree(libc, direct) || traceDisagree(direct, indirect)
    return JailbreakPtraceResult(
      pTraced: libc.traced,
      sysctlReturn: libc.ok ? 0 : -1,
      rawTraced: shown.traced,
      rawReturn: shown.code,
      rawFailed: !shown.ok,
      detected: detected,
      hookMismatch: hookMismatch
    )
  }

  nonisolated private static func probeGetppid() -> JailbreakGetppidResult {
    let libc = getppid()
    let direct = jb_sys_getppid()
    let indirect = jb_sys_getppid_indirect()
    let directOK = direct.carry == 0
    let indirectOK = indirect.carry == 0
    let directValue = Int32(truncatingIfNeeded: direct.value)
    let indirectValue = Int32(truncatingIfNeeded: indirect.value)
    let hookMismatch = directOK != indirectOK
      || (directOK && libc != directValue)
      || (indirectOK && libc != indirectValue)
    #if targetEnvironment(simulator)
    let onSimulator = true
    #else
    let onSimulator = false
    #endif
    let directAbnormal = directOK && directValue != 1
    let indirectAbnormal = indirectOK && indirectValue != 1
    let failed = !directOK || !indirectOK
    let parentHit = !onSimulator && (directAbnormal || indirectAbnormal || failed)
    let simulatorSuppressed = onSimulator && !hookMismatch && !failed && (directAbnormal || indirectAbnormal)
    return JailbreakGetppidResult(
      libcParent: libc,
      directValue: directValue,
      directOK: directOK,
      indirectValue: indirectValue,
      indirectOK: indirectOK,
      detected: parentHit || hookMismatch || failed,
      hookMismatch: hookMismatch,
      simulatorSuppressed: simulatorSuppressed
    )
  }

  // MARK: sysctl helpers

  nonisolated private struct MIBLookup {
    let mib: [Int32]
    let errno: Int32
    var ok: Bool { !mib.isEmpty }
  }

  private struct SysctlText {
    let ok: Bool
    let code: Int32
    let text: String
  }

  private struct TraceRead {
    let ok: Bool
    let code: Int32
    let traced: Bool
  }

  nonisolated private static func resolveBootargsMIB() -> MIBLookup {
    var mib = [Int32](repeating: 0, count: 8)
    var length = mib.count
    errno = 0
    let status = sysctlnametomib("kern.bootargs", &mib, &length)
    let err = errno
    guard status == 0, length > 0 else {
      return MIBLookup(mib: [], errno: err)
    }
    return MIBLookup(mib: Array(mib.prefix(length)), errno: 0)
  }

  nonisolated private static func hasBootargMarker(_ text: String) -> Bool {
    let lowered = text.lowercased()
    return bootargMarkers.contains { lowered.contains($0) }
  }

  nonisolated private static func bootargsDisagree(_ lhs: SysctlText, _ rhs: SysctlText) -> Bool {
    if lhs.ok != rhs.ok { return true }
    if lhs.ok && hasBootargMarker(lhs.text) != hasBootargMarker(rhs.text) { return true }
    return false
  }

  nonisolated private static func traceDisagree(_ lhs: TraceRead, _ rhs: TraceRead) -> Bool {
    if lhs.ok != rhs.ok { return true }
    if lhs.ok && lhs.traced != rhs.traced { return true }
    return false
  }

  nonisolated private static func libcSysctlText(mib: [Int32]) -> SysctlText {
    var mib = mib
    var buffer = [CChar](repeating: 0, count: 2048)
    var size = buffer.count
    errno = 0
    let result = sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0)
    let err = errno
    if result == 0 {
      let text = size > 0 ? String(cString: buffer) : ""
      return SysctlText(ok: true, code: 0, text: text)
    }
    return SysctlText(ok: false, code: err, text: "")
  }

  nonisolated private static func rawSysctlText(mib: [Int32], indirect: Bool) -> SysctlText {
    var mib = mib
    var buffer = [CChar](repeating: 0, count: 2048)
    var size = buffer.count
    let nameCount = u_int(mib.count)
    let call = mib.withUnsafeMutableBufferPointer { mibPtr -> jb_svc_result in
      buffer.withUnsafeMutableBufferPointer { buf in
        var localSize = size
        let oldp = UnsafeMutableRawPointer(buf.baseAddress)
        let result: jb_svc_result
        if indirect {
          result = jb_sys_sysctl_indirect(mibPtr.baseAddress, nameCount, oldp, &localSize, nil, 0)
        } else {
          result = jb_sys_sysctl(mibPtr.baseAddress, nameCount, oldp, &localSize, nil, 0)
        }
        size = localSize
        return result
      }
    }
    let ok = call.carry == 0 && call.value == 0
    let text = ok && size > 0 ? String(cString: buffer) : ""
    let code: Int32 = ok ? 0 : Int32(truncatingIfNeeded: call.value)
    return SysctlText(ok: ok, code: code, text: text)
  }

  nonisolated private static func libcTrace() -> TraceRead {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    errno = 0
    let result = sysctl(&name, u_int(name.count), &info, &size, nil, 0)
    let err = errno
    let ok = result == 0
    let traced = ok && (info.kp_proc.p_flag & P_TRACED) != 0
    return TraceRead(ok: ok, code: ok ? 0 : err, traced: traced)
  }

  nonisolated private static func rawTrace(indirect: Bool) -> TraceRead {
    var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    let call = name.withUnsafeMutableBufferPointer { namePtr -> jb_svc_result in
      withUnsafeMutablePointer(to: &info) { infoPtr in
        withUnsafeMutablePointer(to: &size) { sizePtr in
          let oldp = UnsafeMutableRawPointer(infoPtr)
          if indirect {
            return jb_sys_sysctl_indirect(namePtr.baseAddress, 4, oldp, sizePtr, nil, 0)
          }
          return jb_sys_sysctl(namePtr.baseAddress, 4, oldp, sizePtr, nil, 0)
        }
      }
    }
    let ok = call.carry == 0 && call.value == 0
    let traced = ok && (info.kp_proc.p_flag & P_TRACED) != 0
    let code: Int32 = ok ? 0 : Int32(truncatingIfNeeded: call.value)
    return TraceRead(ok: ok, code: code, traced: traced)
  }
}
