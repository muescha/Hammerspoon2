// Descriptions of the JavaScript built-in globals that TypeScript's library declarations
// (lib.es*.d.ts) leave undocumented, for the Console's completion (TypeScriptLanguageService.swift
// loads this file for JavaScript and TypeScript input alike).
//
// `Math` or `JSON` carry a doc comment in lib.es5.d.ts, but `declare var Array: ArrayConstructor`,
// `declare namespace Intl` and `declare namespace Reflect` have none, and `globalThis` has no
// declaration at all: TypeScript makes it up. So each such global is a property of this interface
// and carries its documentation as JSDoc. The language service uses it for a global from the
// library whose own documentation is empty; a variable of the same name from the Console's input
// keeps its own.
//
// scripts/docs/check/check-console-globals.js fails when a global TypeScript offers has no
// documentation from either place, or an entry here is no longer needed.
//
// Tags:
//   @console  how the Console (and hs2) differs from a plain script or module
//
// No @see with a URL: the docs panel would grow as wide as the link. The descriptions are written
// for this file.

interface __HSGlobals {
    /**
     * An error that wraps several errors in its `errors` array, e.g. the rejection of
     * `Promise.any()` when every promise rejects.
     */
    AggregateError: never;

    /**
     * Creates and works with arrays: ordered lists of values. `Array.from()` builds one from any
     * iterable or array-like value, `Array.isArray()` tells arrays apart from other objects.
     */
    Array: never;

    /**
     * Atomic operations (`add`, `load`, `store`, `wait`, …) on the integer views of a
     * `SharedArrayBuffer`, for memory shared between threads.
     * @console JavaScriptCore has no `SharedArrayBuffer` here, so there is nothing to share.
     */
    Atomics: never;

    /**
     * Converts a value to a bigint, an integer of any size: `BigInt("9007199254740993")`, or write
     * a literal with an `n` suffix: `123n`. It is not called with `new`.
     */
    BigInt: never;

    /**
     * Converts a value to `true` or `false` by JavaScript's truthiness rules: `Boolean(0)` is
     * `false`, `Boolean("0")` is `true`. Often passed to `filter(Boolean)` to drop empty values.
     */
    Boolean: never;

    /**
     * A view to read and write numbers of any size and byte order at any offset of an
     * `ArrayBuffer`: `getUint16(offset, littleEndian)`, `setFloat32(…)`, ….
     */
    DataView: never;

    /**
     * The base of all errors: `new Error(message, { cause })`. `throw` it to signal a failure;
     * `message`, `name`, `stack` and `cause` describe what went wrong.
     */
    Error: never;

    /** An error about the global `eval()` function. The engine no longer throws it itself. */
    EvalError: never;

    /**
     * Calls a function after an object it watches was garbage collected:
     * `registry.register(object, heldValue)`. When, and whether at all, is up to the engine.
     */
    FinalizationRegistry: never;

    /**
     * The global object itself, under the same name everywhere (it is `window` in a browser and
     * `global` in Node.js). Global functions and variables declared with `var` are its
     * properties; top-level `let`, `const` and `class` declarations are not.
     */
    globalThis: never;

    /** The number larger than any other; `-Infinity` is the smallest. `1 / 0` is `Infinity`. */
    Infinity: never;

    /**
     * Locale-aware formatting and comparison: numbers and currencies (`Intl.NumberFormat`), dates
     * and times (`Intl.DateTimeFormat`), relative times, lists, plurals, sorting (`Intl.Collator`)
     * and splitting text into words or graphemes (`Intl.Segmenter`).
     */
    Intl: never;

    /**
     * The base of all iterators. `Iterator.from()` makes one from any iterable, and its helper
     * methods (`map`, `filter`, `take`, `drop`, `toArray`, …) work lazily, one value at a time.
     */
    Iterator: never;

    /**
     * A collection of key/value pairs in insertion order, with keys of any type, objects included:
     * `get`, `set`, `has`, `delete` and `size`.
     */
    Map: never;

    /**
     * "Not a number", the result of an invalid calculation like `0 / 0`. It is not equal to
     * anything, itself included: test with `Number.isNaN()`.
     */
    NaN: never;

    /**
     * Wraps an object so that the functions of a handler intercept the operations on it (reading
     * and setting properties, calls, `in`, …): `new Proxy(target, handler)`.
     */
    Proxy: never;

    /** An error for a value outside the allowed range, e.g. `new Array(-1)` or `(1).toFixed(200)`. */
    RangeError: never;

    /** An error for a name that is not declared, or a `let`/`const` used before its declaration. */
    ReferenceError: never;

    /**
     * The object operations as functions: `Reflect.get`, `set`, `has`, `ownKeys`,
     * `defineProperty`, `apply`, `construct`, …. They match the traps of a `Proxy` handler, which
     * uses them to pass an operation on to the target.
     */
    Reflect: never;

    /**
     * A regular expression, to match patterns in strings: `new RegExp(pattern, flags)` or the
     * literal `/pattern/flags`. Used by `test`, `exec` and string methods like `match` and
     * `replace`.
     */
    RegExp: never;

    /**
     * A collection of unique values in insertion order: `add`, `has`, `delete` and `size`, plus
     * `union`, `intersection`, `difference` and more to combine sets.
     */
    Set: never;

    /**
     * Memory that several threads can see at once, used with `Atomics`.
     * @console JavaScriptCore doesn't offer it here: `typeof SharedArrayBuffer` is `"undefined"`.
     */
    SharedArrayBuffer: never;

    /**
     * Creates symbols, unique values used as property keys that can't collide with any other key:
     * `Symbol("description")`. `Symbol.for()` shares one by name, and well-known symbols like
     * `Symbol.iterator` customize how the language treats an object. It is not called with `new`.
     */
    Symbol: never;

    /** An error for code that is not valid JavaScript, thrown when it is parsed (e.g. by `eval`). */
    SyntaxError: never;

    /**
     * An error for a value of the wrong type, e.g. calling something that is not a function or
     * reading a property of `undefined`.
     */
    TypeError: never;

    /**
     * The value of a variable that has none, a missing property or argument, and of a function
     * without `return`. Compare with `=== undefined`.
     */
    undefined: never;

    /** An error for a malformed URI given to `encodeURI`, `decodeURIComponent` or their kin. */
    URIError: never;

    /**
     * A map whose keys are objects held weakly: an entry goes away with its key once nothing else
     * refers to it. For data attached to objects you don't own. Not iterable.
     */
    WeakMap: never;

    /**
     * Refers to an object without keeping it from being garbage collected: `deref()` returns the
     * object, or `undefined` once it was collected.
     */
    WeakRef: never;

    /**
     * A set of objects held weakly: an object goes away from it once nothing else refers to it.
     * For marking objects, e.g. as already seen. Not iterable.
     */
    WeakSet: never;
}
