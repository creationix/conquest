import 'dart:ffi';
import 'dart:typed_data';

@Native<Pointer<Void> Function()>(symbol: 'core_ffi_new')
external Pointer<Void> _new();
@Native<Void Function(Pointer<Void>)>(symbol: 'core_ffi_delete')
external void _delete(Pointer<Void> p);
@Native<Pointer<Uint8> Function(Pointer<Void>)>(symbol: 'core_ffi_memory')
external Pointer<Uint8> _memory(Pointer<Void> p);
@Native<Uint32 Function(Pointer<Void>)>(symbol: 'core_buffer')
external int _offset(Pointer<Void> p);
@Native<Int32 Function(Pointer<Void>)>(symbol: 'core_ffi_trap')
external int _trap(Pointer<Void> p);
@Native<Void Function(Pointer<Void>)>(symbol: 'core_polish')
external void _polish(Pointer<Void> p);
@Native<Void Function(Pointer<Void>)>(symbol: 'core_plan')
external void _plan(Pointer<Void> p);
@Native<Void Function(Pointer<Void>)>(symbol: 'core_value_plan')
external void _valuePlan(Pointer<Void> p);
@Native<Void Function(Pointer<Void>)>(symbol: 'core_assess')
external void _assess(Pointer<Void> p);
@Native<Void Function(Pointer<Void>)>(symbol: 'core_describe')
external void _describe(Pointer<Void> p);
@Native<Void Function(Pointer<Void>)>(symbol: 'core_fleet')
external void _fleet(Pointer<Void> p);

@Native<Void Function(Pointer<Void>)>(symbol: 'core_spread')
external void _spread(Pointer<Void> p);

// A separate Wasm instance per Dart isolate. The kernels never grow memory.
final class _Instance implements Finalizable {
  static final _free = NativeFinalizer(Native.addressOf(_delete));
  final handle = _new();
  _Instance() {
    if (handle == nullptr) throw StateError('Cannot initialize Conquest core');
    _free.attach(this, handle);
  }

  void run(void Function(Pointer<Void>) fn) {
    fn(handle);
    if (_trap(handle) != 0) throw StateError('Conquest core trapped (${_trap(handle)})');
  }
}

final _instance = _Instance();
final Int32List words = (_memory(_instance.handle) + _offset(_instance.handle)).cast<Int32>().asTypedList(16384);
void polish() => _instance.run(_polish);
void fleet() => _instance.run(_fleet);
void describe() => _instance.run(_describe);
void assess() => _instance.run(_assess);
void valuePlan() => _instance.run(_valuePlan);
void plan() => _instance.run(_plan);
void spread() => _instance.run(_spread);

int imul(int a, int b) => a * b;
