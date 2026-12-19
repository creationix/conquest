# core: an Encantis program as a C library

Written by `encantis lib --checks bounds` (encantis 0.8.1, 1.0.42).
`core.c` and `core.h` are the program, translated from its release wasm module (as `encantis wasm --release` writes it) by wabt's wasm2c;
the `wasm-rt*` files are wasm2c's runtime, set up at the top of `wasm-rt.h` for the checks
chosen. `core-ffi.h` and `core-ffi.c` are the same exports as plain functions for an FFI.
Compile the C files with the program (`cc -O2 -c core.c wasm-rt-exceptions-impl.c wasm-rt-impl.c wasm-rt-mem-impl.c core-ffi.c`), link with `-lm`
where the C library keeps its math apart (Linux, Android), and link one copy of the runtime into
a program.

## From an FFI (dart:ffi, JNI, Swift, ctypes)

`core-ffi.h` has one function per export, with fixed-size C types, and an opaque instance:

```c
core_ffi* p = core_ffi_new();          // NULL if it could not be made
uint32_t r = core_<export>(p, ...);    // 0 if the call trapped, or an earlier one did
if (core_ffi_trap(p) != 0) {          // the instance's first trap, 0 for none
  /* core_ffi_trap_text(code) says why; delete the instance and make a new one */
}
core_ffi_delete(p);
```

Each export catches its own trap, so a trap never ends the process. A trap stays with the
instance: each later call returns 0 without running, so one check after a series of calls sees
a trap in any of them. The runtime is set up on
the first call from each thread; before a thread that called in ends, call
`core_ffi_thread_end()` on it, which frees what was set up for it (a signal stack with guard
pages). Use an instance from one thread at a time. A Dart isolate that makes its own instance
and calls only that one is enough. An export that takes or gives a host reference, or gives
more than one result, has no FFI function: `core-ffi.h` names them. Values go in and out as
arguments and results. Where the program gives a pointer or a slice, that is an offset into
its memory (`core_ffi_memory(p)`, `core_ffi_memory_size(p)` bytes), whose address can change
when the memory grows. A `?*T` is the offset, 0 for none, and a `?[]T` the offset and the length, offset
0 for none: a plain pointer is never 0. Build the FFI as a
shared library, for example:

- macOS: `cc -O2 -shared -fvisibility=hidden -o libcore.dylib core.c wasm-rt-exceptions-impl.c wasm-rt-impl.c wasm-rt-mem-impl.c core-ffi.c`
- Android (NDK, each ABI): `$CC -O2 -shared -fPIC -fvisibility=hidden -o libcore.so core.c wasm-rt-exceptions-impl.c wasm-rt-impl.c wasm-rt-mem-impl.c core-ffi.c -lm`
- iOS: compile the same files into the app or a static framework (`--checks bounds`)
- Windows (MSVC): `cl /O2 /LD /DCORE_FFI_DLL core.c wasm-rt-exceptions-impl.c wasm-rt-impl.c wasm-rt-mem-impl.c core-ffi.c /Fecore.dll` (`--checks bounds`)

## From C

```c
#include "wasm-rt-impl.h"
#include "core.h"

wasm_rt_init();                       // once per process
w2c_core m;
wasm2c_core_instantiate(&m);          // an imported function's module is an argument too
wasm_rt_trap_t trap = wasm_rt_impl_try();
if (trap == WASM_RT_TRAP_NONE) {
  /* call exports: w2c_core_<export>(&m, ...) */
} else {
  /* the call trapped: wasm_rt_strerror(trap) says why */
}
wasm2c_core_free(&m);
wasm_rt_free();
```

A trap jumps back to the last `wasm_rt_impl_try()`; with none, it aborts the process. Pointers
and slices in the program are offsets into its own memory (`w2c_core_memory(&m)->data`), not the
program's pointers: copy data in and out through that memory.

Checks (`--checks`): `auto` is wasm2c's own choice (guard pages on 64-bit with a gcc-like
compiler, bounds checks elsewhere, MSVC too); `guard` reserves 8 GiB of address space and catches an access out of bounds with
a signal handler, at no cost per access (64-bit only); `bounds` checks each access (works
everywhere, slower); `none` checks no load or store and does not count the call depth, so an
access out of bounds reads or writes the program's own memory and very deep recursion crashes.

Which to use: `guard` on 64-bit desktops and Android arm64-v8a and x86_64, where the app may
install a signal handler; `bounds` on 32-bit (armeabi-v7a, which has no guard pages), on iOS
(whose apps get far less than 8 GiB of address space), with MSVC (whose guard pages wabt allows
only with `/DWASM_RT_NONCONFORMING_ALLOW_OOB_READ_ELIMINATION=1`, under which a read whose value
is not used can be compiled away and not trap), and in a process whose signal handlers belong to
someone else. `auto` picks guard pages wherever they compile, so name the checks for
a build that goes to more than one platform.
