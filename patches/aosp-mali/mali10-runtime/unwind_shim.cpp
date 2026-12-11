// Minimal libc ABI shim for the Android 11 g13p0 Mali userspace on Android 10.
// The A11 libGLES_mali/libc++ reference _Unwind_*@LIBC_R and strtod_l@LIBC_O,
// which Android 10's bionic does not export.  The Mali driver is C and does
// not throw exceptions in normal operation; these stubs satisfy the dynamic
// linker (and abort if unwinding is actually attempted).
#include <locale.h>
#include <stdint.h>
#include <stdlib.h>
#include <unwind.h>

extern "C" {

void _Unwind_Resume(struct _Unwind_Exception*) {
    abort();
}

_Unwind_Reason_Code _Unwind_RaiseException(struct _Unwind_Exception*) {
    abort();
}

void _Unwind_DeleteException(struct _Unwind_Exception*) {}

_Unwind_Ptr _Unwind_GetIP(struct _Unwind_Context*) {
    return 0;
}

_Unwind_Ptr _Unwind_GetIPInfo(struct _Unwind_Context*, int* ip_before_insn) {
    if (ip_before_insn) *ip_before_insn = 0;
    return 0;
}

_Unwind_Ptr _Unwind_GetLanguageSpecificData(struct _Unwind_Context*) {
    return 0;
}

_Unwind_Ptr _Unwind_GetRegionStart(struct _Unwind_Context*) {
    return 0;
}

void _Unwind_SetGR(struct _Unwind_Context*, int, _Unwind_Word) {}

void _Unwind_SetIP(struct _Unwind_Context*, _Unwind_Ptr) {}

double strtod_l(const char* nptr, char** endptr, locale_t) {
    return strtod(nptr, endptr);
}

float strtof_l(const char* nptr, char** endptr, locale_t) {
    return strtof(nptr, endptr);
}

}  // extern "C"
