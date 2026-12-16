# JS Text Encoding Builtins

## Overview

Building on top of the [JS String Builtins proposal](https://github.com/WebAssembly/js-string-builtins) this proposal adds builtins for encoding and decoding UTF-8 strings in linear memory to and from JavaScript strings.

## Goals

This proposal intends to serve Wasm toolchains that store strings in UTF-8. The provided functions should not require additional memory copies on the users side nor should the user have to account for engine-specific optimizations.

A good example is [Emscripten's implementation](https://github.com/emscripten-core/emscripten/blob/2760f83517e969fc31e19c3f11b973bfad5f6951/src/lib/libstrings.js#L33-L93), which specifically optimizes string decoding for short strings. Optimizations like these should be handled by the implementer, not the user.

When encoding JS strings to linear memory, memory has to be pre-allocated on the users side. This often is implemented with various optimizations strategies to avoid the overhead of measuring the resulting UTF-8 string size. Addressing this is a non-goal of this proposal.

## Memory References (`memref`)

Rather than passing linear memories to builtins as untyped `externref` values (which requires JS glue to thread `WebAssembly.Memory` back into Wasm, cannot reference private unexported memories, and forces dynamic `WebAssembly.Memory` casts and wrapper indirections), or leaking module-internal memory indices across module boundaries (which breaks tools such as module merging), this proposal introduces first-class **memory references** following the `funcref` / `ref.func` model:

* **Abstract heap types:** `mem` (tentative opcode `0x67`) and its bottom type `nomem` (tentative opcode `0x76`), forming a disjoint reference hierarchy (`nomem <: mem`), with reference type shorthands `memref = (ref null mem)` and `nullmemref = (ref null nomem)`.
* **Instruction:** `ref.memory $memidx : [] -> [(ref mem)]` (tentative opcode `0xD7`), taking a static `memidx` immediate validated against the module's memory index space and evaluating to a non-null reference to that module instance's memory. Because `$memidx` is a static immediate, linkers and module-merging tools rewrite it just like `memory.size` or `ref.func`. (`ref.memory` is intentionally non-constant in this minimal iteration to avoid changing module instantiation order; allowing it in constant expressions later is backwards-compatible.)
* **JS API integration:** At the JS boundary, `memref` maps to and from `WebAssembly.Memory` (via the existing `[[Memory]]` internal slot and agent `Memory object cache`), and `"memref"` is added to `ValueType` and `TableKind`. Passing `(ref.memory $x)` directly to a builtin requires no JS `WebAssembly.Memory` wrapper allocation or dynamic type check, while remaining directly polyfillable in JS.

```wat
(module
  (import "wasm:text-encoding" "decodeStringFromUTF8Memory"
    (func $decode (param memref i64 i64) (result (ref extern))))
  (memory $mem 1)
  (func (export "read") (param $start i64) (param $end i64) (result (ref extern))
    (call $decode (ref.memory $mem) (local.get $start) (local.get $end)))
)
```

Note: Using abstract `mem` / `nomem` is forwards-compatible with future typed memory references (e.g. `mem32` / `mem64` or `memtype` subtypes), since narrowing `ref.memory`'s result type to a subtype of `(ref mem)` preserves backwards compatibility.

## API

### "wasm:text-encoding" "decodeStringFromUTF8Array"

```js
/// Decode the specified GC `array` range using UTF-8 into a JS string.
///
/// This function traps if `array` is `null`.
///
/// The range is given by [start, end). This function traps if the range is
/// outside the bounds of `array`.
func decodeStringFromUTF8Array(
  array: ref null (array (mut i8)),
  start: i32,
  end: i32
) -> (ref extern)
{
  start >>>= 0;
  end >>>= 0;

  if (array === null)
    trap();

  if (start > end ||
      end > array.length)
    trap();

  let decoder = new TextDecoder("utf-8", {
    fatal: false,
    ignoreBOM: false,
  });
  let bytesLength = end - start;
  let view = new Uint8Array(array, start, bytesLength);

  return decoder.decode(view);
}
```

### "wasm:text-encoding" "decodeStringFromUTF8Memory"

```js
/// Decode the specified linear memory range using UTF-8 into a JS string.
///
/// This function traps if `memory` is `null`.
///
/// The range is given by [start, end). This function traps if the range is
/// outside the bounds of the memory.
func decodeStringFromUTF8Memory(
  memory: memref,
  start: i64,
  end: i64
) -> (ref extern)
{
  if (memory === null)
    trap();

  start = BigInt.asUintN(64, start);
  end = BigInt.asUintN(64, end);

  if (start > end ||
      end > BigInt(memory.buffer.byteLength))
    trap();

  let decoder = new TextDecoder("utf-8", {
    fatal: false,
    ignoreBOM: false,
  });
  let bytesLength = Number(end - start);
  let view = new Uint8Array(memory.buffer, Number(start), bytesLength);

  return decoder.decode(view);
}
```

### "wasm:text-encoding" "measureStringAsUTF8"

```js
/// Returns the number of bytes a JS string would occupy when encoded as UTF-8.
///
/// This function traps if `string` is not a JS string.
func measureStringAsUTF8(
  string: externref
) -> i64
{
  if (typeof string !== "string")
    trap();

  let encoder = new TextEncoder();
  let bytes = encoder.encode(string);

  return bytes.length;
}
```

### "wasm:text-encoding" "encodeStringIntoUTF8Array"

```js
/// Encode a JS string into a GC `array` using
/// the UTF-8 encoding. This uses the replacement character for unpaired
/// surrogates and so it doesn't support lossless round-tripping with
/// `decodeStringFromUTF8Array`.
///
/// Returns the number of bytes read and written.
///
/// This function traps if `array` or `string` are not a GC `array` and `string` respectively.
///
/// The memory range is given by [start, end). This function traps if the range is
/// outside the bounds of the `array`.
func encodeStringIntoUTF8Array(
  array: ref null (array (mut i8))
  string: externref,
  start: i32,
  end: i32
) -> (i32, i32)
{
  start >>>= 0;
  end >>>= 0;

  if (array === null)
    trap();

  if (typeof string !== "string")
    trap();
    
  if (start > end ||
      end > array.length)
    trap();

  let encoder = new TextEncoder();
  let bytesLength = end - start;
  let view = new Uint8Array(array, start, bytesLength);

  let { read, written } = encoder.encodeInto(view);
  return [read, written];
}
```

### "wasm:text-encoding" "encodeStringIntoUTF8Memory"

```js
/// Encode a JS string into linear memory using
/// the UTF-8 encoding. This uses the replacement character for unpaired
/// surrogates and so it doesn't support lossless round-tripping with
/// `decodeStringFromUTF8Memory`.
///
/// Returns the number of code units read and bytes written.
///
/// This function traps if `memory` is `null` or `string` is not a `string`.
///
/// The memory range is given by [start, end). This function traps if the range is
/// outside the bounds of the memory.
func encodeStringIntoUTF8Memory(
  memory: memref,
  string: externref,
  start: i64,
  end: i64
) -> (i64, i64)
{
  if (memory === null)
    trap();

  if (typeof string !== "string")
    trap();

  start = BigInt.asUintN(64, start);
  end = BigInt.asUintN(64, end);

  if (start > end ||
      end > BigInt(memory.buffer.byteLength))
    trap();

  let encoder = new TextEncoder();
  let bytesLength = Number(end - start);
  let view = new Uint8Array(memory.buffer, Number(start), bytesLength);

  let { read, written } = encoder.encodeInto(string, view);
  return [BigInt(read), BigInt(written)];
}
```

## FAQ

### What about WTF-16 user strings?

A more appropriate proposal already exists: [Reference-Typed Strings](https://github.com/WebAssembly/stringref). Notably it does not work with linear memory to facilitate zero-copy handling of WTF-16 host strings.

### Why `memref` instead of `externref` or a numeric memory index?

* **Versus `externref`:** Passing `WebAssembly.Memory` as an `externref` requires JS glue to import or bounce back an exported memory (making private, unexported memories unusable) and requires runtime JS object / `instanceof WebAssembly.Memory` checks plus wrapper indirection on every call. With `memref`, `ref.memory $x` produces a statically typed `(ref mem)` directly from any module memory, allowing engines to access the underlying memory instance directly without JS wrapper allocation or dynamic casts.
* **Versus a memory index operand or mangled import name:** Builtin imports are ordinary functions outside a module's index space—they have no lexical caller instance and leaking module-internal memory indices across module boundaries breaks module merging and linking tools. `ref.memory $memidx` keeps `$memidx` as a static immediate inside the module (just like `ref.func` and `memory.size`), preserving encapsulation while producing a first-class reference value.
* **Why nullable `memref` (`(ref null mem)`) in the builtin signatures?** Matching `array: ref null (array (mut i8))` in the GC array builtins, accepting nullable `memref` allows passing either a non-null `(ref mem)` directly from `ref.memory` (where engines can elide the null check) or a nullable `memref` from a table or global.

### What about worklets?

While according to the WHATWG Encoding Standard the Text Encoding API should be exposed in worklets, this is [still an unclear edge-case](https://github.com/WebAudio/web-audio-api/issues/2499). However, most of the discussion is [centered around allocating APIs](https://github.com/whatwg/encoding/issues/356) like `TextEncode.encode()`, which we don't use here.

### What about substring de/encoding?

The JS String Builtins proposal already exposes [`"wasm:js-string" "substring"`](https://github.com/WebAssembly/js-string-builtins/blob/81bfc5fb7b8277c6b7d1b0a8f6e57cb31a7bf080/proposals/js-string-builtins/Overview.md#wasmjs-string-substring). So instead of making the API more complex, we can let users extract a desirable substring.

### `"wasm:text-encoding"` vs `"wasm:js/text-encoding"`.

There is an [ongoing discussion](https://github.com/WebAssembly/esm-integration/issues/118) to change the mapping for JS builtins. Either convention works for us in this proposal.

### Why do the provided functions take `i64` instead of `i32`?

This enables support for the Memory64 proposal.
