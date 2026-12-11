// Minimal libc ABI shim for the Android 11 g13p0 Mali userspace on Android 10.
// A11's libGLES_mali/libc++ reference _Unwind_*@LIBC_R and strtod_l@LIBC_O,
// which Android 10's bionic does not export with those versions.
//
// The unwinder implementations themselves come from the compiler's libgcc
// (linked into this shared library); we only force those objects in and let
// the version script tag them as LIBC_R.  Do not define them here: bionic's
// libgcc already provides them and duplicate symbols fail the link.
#include <locale.h>
#include <stdint.h>
#include <stdlib.h>

struct _Unwind_Exception;
struct _Unwind_Context;

extern "C" {

void _Unwind_Resume(struct _Unwind_Exception*);
int _Unwind_RaiseException(struct _Unwind_Exception*);
void _Unwind_DeleteException(struct _Unwind_Exception*);
uintptr_t _Unwind_GetIP(struct _Unwind_Context*);
uintptr_t _Unwind_GetIPInfo(struct _Unwind_Context*, int*);
uintptr_t _Unwind_GetLanguageSpecificData(struct _Unwind_Context*);
uintptr_t _Unwind_GetRegionStart(struct _Unwind_Context*);
void _Unwind_SetGR(struct _Unwind_Context*, int, uintptr_t);
void _Unwind_SetIP(struct _Unwind_Context*, uintptr_t);

double strtod_l(const char* nptr, char** endptr, locale_t) {
    return strtod(nptr, endptr);
}

float strtof_l(const char* nptr, char** endptr, locale_t) {
    return strtof(nptr, endptr);
}

// Pull the libgcc unwinder objects into the .so so the version script can
// export them.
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
