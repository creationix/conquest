/* core-ffi.h: the program's exports as plain C functions, for an FFI
 * (dart:ffi, JNI, Swift, ctypes) or C. Written by encantis lib.
 *
 * core_ffi_new() makes an instance (NULL if that fails); each export is a
 * function of the instance and the export's own arguments. A call that traps
 * returns 0, and core_ffi_trap() says why (0 while the instance has not
 * trapped). The trap stays: every later call of the instance returns 0
 * without running, so checking once after many calls is enough; delete the
 * instance and make a new one to go on. An instance is
 * used by one thread at a time; each thread that calls one is set up for the
 * runtime on its first call.
 */
#ifndef CORE_FFI_H_
#define CORE_FFI_H_

#include <stdint.h>

#if defined(_WIN32) && defined(CORE_FFI_DLL)
#define CORE_FFI_API __declspec(dllexport)
#elif defined(__GNUC__) || defined(__clang__)
#define CORE_FFI_API __attribute__((visibility("default")))
#else
#define CORE_FFI_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct core_ffi core_ffi;

CORE_FFI_API core_ffi* core_ffi_new(void);
CORE_FFI_API void core_ffi_delete(core_ffi* p);
/* The instance's trap: 0 for none, else wasm2c's code for its first trap */
CORE_FFI_API int32_t core_ffi_trap(const core_ffi* p);
/* What a trap code means, in English */
CORE_FFI_API const char* core_ffi_trap_text(int32_t trap);
/* Frees what the runtime set up for the calling thread. Call it before a
 * thread that called in ends (a worker, an isolate's thread), when its
 * instances are no longer used; a later call on the thread sets it up again. */
CORE_FFI_API void core_ffi_thread_end(void);
/* The program's memory: pointers and slices it gives are offsets into it.
 * The address can change when the memory grows. */
CORE_FFI_API uint8_t* core_ffi_memory(core_ffi* p);
CORE_FFI_API uint64_t core_ffi_memory_size(core_ffi* p);

CORE_FFI_API uint32_t core_buffer(core_ffi* p);
CORE_FFI_API void core_polish(core_ffi* p);
CORE_FFI_API void core_describe(core_ffi* p);
CORE_FFI_API void core_assess(core_ffi* p);
CORE_FFI_API void core_fleet(core_ffi* p);
CORE_FFI_API void core_plan(core_ffi* p);
CORE_FFI_API void core_value_plan(core_ffi* p);
CORE_FFI_API void core_spread(core_ffi* p);

#ifdef __cplusplus
}
#endif

#endif
