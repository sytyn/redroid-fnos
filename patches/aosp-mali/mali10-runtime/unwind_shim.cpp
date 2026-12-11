// Minimal libc ABI shim for the Android 11 g13p0 Mali userspace on Android 10.
// A11's libGLES_mali/libc++ reference _Unwind_*@LIBC_R and strtod_l@LIBC_O,
// which Android 10's bionic does not export.  Do not include <unwind.h> here:
// the bionic header already provides inline/typed definitions that conflict
// with the flat C symbols we need to export.  The Mali driver is C and does
// not throw exceptions in normal operation; abort if unwinding is attempted.
#include <locale.h>
#include <stdint.h>
#include <stdlib.h>

struct _Unwind_Exception;
struct _Unwind_Context;

extern "C" {

void _Unwind_Resume(struct _Unwind_Exception*) {
    abort();
}

int _Unwind_RaiseException(struct _Unwind_Exception*) {
    abort();
}

void _Unwind_DeleteException(struct _Unwind_Exception*) {}

uintptr_t _Unwind_GetIP(struct _Unwind_Context*) {
    return 0;
}

uintptr_t _Unwind_GetIPInfo(struct _Unwind_Context*, int* ip_before_insn) {
    if (ip_before_insn) *ip_before_insn = 0;
    return 0;
}

uintptr_t _Unwind_GetLanguageSpecificData(struct _Unwind_Context*) {
    return 0;
}

uintptr_t _Unwind_GetRegionStart(struct _Unwind_Context*) {
    return 0;
}

void _Unwind_SetGR(struct _Unwind_Context*, int, uintptr_t) {}

void _Unwind_SetIP(struct _Unwind_Context*, uintptr_t) {}

double strtod_l(const char* nptr, char** endptr, locale_t) {
    return strtod(nptr, endptr);
}

float strtof_l(const char* nptr, char** endptr, locale_t) {
    return strtof(nptr, endptr);
}

}  // extern "C"
