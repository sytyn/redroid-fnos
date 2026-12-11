// Minimal libc ABI shim for the Android 11 g13p0 Mali userspace on Android 10.
// A11's libGLES_mali/libc++ reference _Unwind_*@LIBC_R and strtod_l@LIBC_O,
// which Android 10's bionic does not export with those versions.
//
// The unwinder symbols are strong stubs (libgcc duplicates are tolerated);
// the Mali driver is C and does not throw in normal operation.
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

// ARM EHABI virtual-register API used by the 32-bit libc++.
int _Unwind_VRS_Get(void*, int, uint32_t, int, void*) {
    return 1;  // _URC_VRS_STOP
}

int _Unwind_VRS_Set(void*, int, uint32_t, int, void*) {
    return 1;
}

// ARM EHABI frame unwinder referenced by the 32-bit libc++.
int __gnu_unwind_frame(void*, void*) {
    return 9;  // _URC_FAILURE
}

double strtod_l(const char* nptr, char** endptr, locale_t) {
    return strtod(nptr, endptr);
}

float strtof_l(const char* nptr, char** endptr, locale_t) {
    return strtof(nptr, endptr);
}

// Keep the weak _Unwind_* definitions from being garbage-collected.
__attribute__((used)) static void (*const kUnwindKeepAlive[])() = {
    reinterpret_cast<void (*)()>(&_Unwind_Resume),
    reinterpret_cast<void (*)()>(&_Unwind_RaiseException),
    reinterpret_cast<void (*)()>(&_Unwind_DeleteException),
    reinterpret_cast<void (*)()>(&_Unwind_GetIP),
    reinterpret_cast<void (*)()>(&_Unwind_GetIPInfo),
    reinterpret_cast<void (*)()>(&_Unwind_GetLanguageSpecificData),
    reinterpret_cast<void (*)()>(&_Unwind_GetRegionStart),
    reinterpret_cast<void (*)()>(&_Unwind_SetGR),
    reinterpret_cast<void (*)()>(&_Unwind_SetIP),
};

}  // extern "C"
