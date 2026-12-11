// Minimal libc ABI shim for the Android 11 g13p0 Mali userspace on Android 10.
// A11's libGLES_mali/libc++ reference _Unwind_*@LIBC_R and strtod_l@LIBC_O,
// which Android 10's bionic does not export with those versions.
//
// The unwinder symbols are weak: if libgcc provides a real implementation it
// wins; otherwise these stubs satisfy the dynamic linker.  The Mali driver is
// C and does not throw in normal operation.
#include <locale.h>
#include <stdint.h>
#include <stdlib.h>

struct _Unwind_Exception;
struct _Unwind_Context;

extern "C" {

__attribute__((weak)) void _Unwind_Resume(struct _Unwind_Exception*) {
    abort();
}

__attribute__((weak)) int _Unwind_RaiseException(struct _Unwind_Exception*) {
    abort();
}

__attribute__((weak)) void _Unwind_DeleteException(struct _Unwind_Exception*) {}

__attribute__((weak)) uintptr_t _Unwind_GetIP(struct _Unwind_Context*) {
    return 0;
}

__attribute__((weak)) uintptr_t _Unwind_GetIPInfo(struct _Unwind_Context*, int* ip_before_insn) {
    if (ip_before_insn) *ip_before_insn = 0;
    return 0;
}

__attribute__((weak)) uintptr_t _Unwind_GetLanguageSpecificData(struct _Unwind_Context*) {
    return 0;
}

__attribute__((weak)) uintptr_t _Unwind_GetRegionStart(struct _Unwind_Context*) {
    return 0;
}

__attribute__((weak)) void _Unwind_SetGR(struct _Unwind_Context*, int, uintptr_t) {}

__attribute__((weak)) void _Unwind_SetIP(struct _Unwind_Context*, uintptr_t) {}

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
