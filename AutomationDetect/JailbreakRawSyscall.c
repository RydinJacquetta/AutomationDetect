//
//  JailbreakRawSyscall.c
//  AutomationDetect
//
//  Raw arm64 svc #0x80. Same class as an SDK inline syscall — not libc.
//

#include "JailbreakRawSyscall.h"

#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

int jb_libc_stat(const char *path) {
  if (path == NULL) {
    return EINVAL;
  }
  struct stat st;
  errno = 0;
  if (stat(path, &st) == 0) {
    return 0;
  }
  return errno != 0 ? errno : EACCES;
}

#if defined(__arm64__)

enum {
  jb_sys_access_number = 33,
  jb_sys_getppid_number = 39,
  jb_sys_sysctl_number = 202,
  jb_sys_stat64_number = 338,
};

/// Pins every argument register for the duration of the svc. noinline keeps
/// the compiler from reusing x16 as a scratch between the mov and the svc.
__attribute__((noinline)) static jb_svc_result
jb_svc(int64_t a0, int64_t a1, int64_t a2, int64_t a3, int64_t a4, int64_t a5,
       int64_t a6, int64_t number) {
  register int64_t x0 __asm("x0") = a0;
  register int64_t x1 __asm("x1") = a1;
  register int64_t x2 __asm("x2") = a2;
  register int64_t x3 __asm("x3") = a3;
  register int64_t x4 __asm("x4") = a4;
  register int64_t x5 __asm("x5") = a5;
  register int64_t x6 __asm("x6") = a6;
  register int64_t x16 __asm("x16") = number;
  uint32_t carry = 0;

  __asm__ volatile("svc #0x80\n"
                   "cset %w[cf], cs"
                   : "+r"(x0), [cf] "=r"(carry)
                   : "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5), "r"(x6),
                     "r"(x16)
                   : "memory", "cc");

  jb_svc_result result;
  result.value = x0;
  result.carry = (int32_t)carry;
  return result;
}

static jb_svc_result jb_error(int code) {
  jb_svc_result result;
  result.value = code != 0 ? code : EACCES;
  result.carry = 1;
  return result;
}

int jb_sys_access_f_ok(const char *path) {
  if (path == NULL) {
    return EINVAL;
  }

  register int64_t x0 __asm("x0") = (int64_t)(uintptr_t)path;
  register int64_t x1 __asm("x1") = F_OK;
  register int64_t x16 __asm("x16") = jb_sys_access_number;

  __asm__ volatile("svc #0x80" : "+r"(x0) : "r"(x1), "r"(x16) : "memory", "cc");

  return (int)x0;
}

int jb_sys_access_indirect(const char *path) {
  if (path == NULL) {
    return EINVAL;
  }

  register int64_t x0 __asm("x0") = jb_sys_access_number;
  register int64_t x1 __asm("x1") = (int64_t)(uintptr_t)path;
  register int64_t x2 __asm("x2") = 0;
  register int64_t x16 __asm("x16") = 0;

  __asm__ volatile("svc #0x80"
                   : "+r"(x0)
                   : "r"(x1), "r"(x2), "r"(x16)
                   : "memory", "cc");

  return (int)x0;
}

static jb_svc_result jb_stat64(const char *path, int indirect) {
  if (path == NULL) {
    return jb_error(EINVAL);
  }

  struct stat st;
  memset(&st, 0, sizeof(st));
  if (indirect) {
    return jb_svc(jb_sys_stat64_number, (int64_t)(uintptr_t)path,
                  (int64_t)(uintptr_t)&st, 0, 0, 0, 0, 0);
  }
  return jb_svc((int64_t)(uintptr_t)path, (int64_t)(uintptr_t)&st, 0, 0, 0, 0,
                0, jb_sys_stat64_number);
}

jb_svc_result jb_sys_stat64(const char *path) { return jb_stat64(path, 0); }

jb_svc_result jb_sys_stat64_indirect(const char *path) {
  return jb_stat64(path, 1);
}

jb_svc_result jb_sys_getppid(void) {
  return jb_svc(0, 0, 0, 0, 0, 0, 0, jb_sys_getppid_number);
}

jb_svc_result jb_sys_getppid_indirect(void) {
  return jb_svc(jb_sys_getppid_number, 0, 0, 0, 0, 0, 0, 0);
}

static jb_svc_result jb_sysctl_call(int *name, u_int namelen, void *oldp,
                                    size_t *oldlenp, void *newp, size_t newlen,
                                    int indirect) {
  if (indirect) {
    return jb_svc(jb_sys_sysctl_number, (int64_t)(uintptr_t)name,
                  (int64_t)namelen, (int64_t)(uintptr_t)oldp,
                  (int64_t)(uintptr_t)oldlenp, (int64_t)(uintptr_t)newp,
                  (int64_t)newlen, 0);
  }
  return jb_svc((int64_t)(uintptr_t)name, (int64_t)namelen,
                (int64_t)(uintptr_t)oldp, (int64_t)(uintptr_t)oldlenp,
                (int64_t)(uintptr_t)newp, (int64_t)newlen, 0,
                jb_sys_sysctl_number);
}

jb_svc_result jb_sys_sysctl(int *name, u_int namelen, void *oldp,
                            size_t *oldlenp, void *newp, size_t newlen) {
  return jb_sysctl_call(name, namelen, oldp, oldlenp, newp, newlen, 0);
}

jb_svc_result jb_sys_sysctl_indirect(int *name, u_int namelen, void *oldp,
                                     size_t *oldlenp, void *newp,
                                     size_t newlen) {
  return jb_sysctl_call(name, namelen, oldp, oldlenp, newp, newlen, 1);
}

#else

static int jb_access_errno(const char *path) {
  errno = 0;
  if (access(path, F_OK) == 0) {
    return 0;
  }
  return errno != 0 ? errno : EACCES;
}

static jb_svc_result jb_ok(int64_t value) {
  jb_svc_result result;
  result.value = value;
  result.carry = 0;
  return result;
}

static jb_svc_result jb_error(int code) {
  jb_svc_result result;
  result.value = code != 0 ? code : EACCES;
  result.carry = 1;
  return result;
}

int jb_sys_access_f_ok(const char *path) {
  if (path == NULL) {
    return EINVAL;
  }
  return jb_access_errno(path);
}

int jb_sys_access_indirect(const char *path) {
  return jb_sys_access_f_ok(path);
}

static jb_svc_result jb_stat64_libc(const char *path) {
  if (path == NULL) {
    return jb_error(EINVAL);
  }
  struct stat st;
  if (stat(path, &st) == 0) {
    return jb_ok(0);
  }
  return jb_error(errno);
}

jb_svc_result jb_sys_stat64(const char *path) { return jb_stat64_libc(path); }

jb_svc_result jb_sys_stat64_indirect(const char *path) {
  return jb_stat64_libc(path);
}

jb_svc_result jb_sys_getppid(void) { return jb_ok((int64_t)getppid()); }

jb_svc_result jb_sys_getppid_indirect(void) { return jb_sys_getppid(); }

static jb_svc_result jb_sysctl_libc(int *name, u_int namelen, void *oldp,
                                    size_t *oldlenp, void *newp,
                                    size_t newlen) {
  if (sysctl(name, namelen, oldp, oldlenp, newp, newlen) == 0) {
    return jb_ok(0);
  }
  return jb_error(errno);
}

jb_svc_result jb_sys_sysctl(int *name, u_int namelen, void *oldp,
                            size_t *oldlenp, void *newp, size_t newlen) {
  return jb_sysctl_libc(name, namelen, oldp, oldlenp, newp, newlen);
}

jb_svc_result jb_sys_sysctl_indirect(int *name, u_int namelen, void *oldp,
                                     size_t *oldlenp, void *newp,
                                     size_t newlen) {
  return jb_sysctl_libc(name, namelen, oldp, oldlenp, newp, newlen);
}

#endif
