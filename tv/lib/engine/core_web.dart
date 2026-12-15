import 'dart:js_interop';
import 'dart:typed_data';

@JS('conquestCore.memory.buffer')
external JSArrayBuffer get _memory;
@JS('conquestCore.buffer')
external int _offset();
@JS('conquestCore.polish')
external void polish();
@JS('conquestCore.plan')
external void plan();
@JS('conquestCore.value_plan')
external void valuePlan();
@JS('conquestCore.assess')
external void assess();
@JS('conquestCore.describe')
external void describe();
@JS('conquestCore.fleet')
external void fleet();

@JS('conquestCore.spread')
external void spread();

final Int32List words = Int32List.view(_memory.toDart, _offset(), 16384);

// A JS number can lose low bits on a 32-by-32-bit product.
@JS('Math.imul')
external int imul(int a, int b);
