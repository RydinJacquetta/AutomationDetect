//
//  JailbreakRawSyscall.h
//  AutomationDetect
//
//  arm64 svc #0x80 probes. Carry set means x0 is errno; carry clear means x0 is
//  the syscall return (0 for stat64/sysctl, a pid for getppid).
//

#ifndef JailbreakRawSyscall_h
#define JailbreakRawSyscall_h

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct jb_svc_result {
  int64_t value;
  int32_t carry;
} jb_svc_result;

/// Direct SYS_access: x16 = 33, x0 = path, x1 = F_OK. Returns x0 (0 or errno).
int jb_sys_access_f_ok(const char *path);
/// Indirect form: x16 = 0, x0 = 33, x1 = path, x2 = 0.
int jb_sys_access_indirect(const char *path);

/// libc stat(2). Returns 0, or a positive errno. Used to compare with SYS_stat64.
int jb_libc_stat(const char *path);

/// SYS_stat64 (338). Direct: x16 = 338. Indirect: x16 = 0, x0 = 338.
jb_svc_result jb_sys_stat64(const char *path);
jb_svc_result jb_sys_stat64_indirect(const char *path);

/// SYS_getppid (39). Direct: x16 = 39. Indirect: x16 = 0, x0 = 39.
jb_svc_result jb_sys_getppid(void);
jb_svc_result jb_sys_getppid_indirect(void);

/// SYS_sysctl (202). Same argument order as sysctl(3).
jb_svc_result jb_sys_sysctl(int *name, u_int namelen, void *oldp,
                            size_t *oldlenp, void *newp, size_t newlen);
jb_svc_result jb_sys_sysctl_indirect(int *name, u_int namelen, void *oldp,
                                     size_t *oldlenp, void *newp,
                                     size_t newlen);

#ifdef __cplusplus
}
#endif

#endif /* JailbreakRawSyscall_h */
