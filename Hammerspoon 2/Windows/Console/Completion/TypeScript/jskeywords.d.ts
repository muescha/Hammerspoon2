// Descriptions of the JavaScript keywords for the Console's completion, while the Console's
// input is JavaScript (`console.js` in TypeScriptLanguageService.swift); tskeywords.d.ts is the
// same for TypeScript input. The language service loads `<ext>keywords.d.ts` for the input's
// extension.
//
// TypeScript has no documentation for keywords: they are grammar, not declared symbols, and
// `declare var while` is not allowed. Property names may be any word, reserved ones included,
// so each keyword is a property of this interface and carries its documentation as JSDoc. The
// language service reads it with the type checker for completion entries of kind "keyword".
//
// It is also the list of keywords offered: a keyword TypeScript suggests without an entry here
// is left out. For a .js file TypeScript also suggests `as`, `satisfies`, `asserts`, `accessor`
// (TypeScript only) and `package` (reserved, no use), which have none.
//
// Tags:
//   @category the group it belongs to (loop, declaration, operator, …), shown next to the name
//             in the completion list as "JS keyword · loop"
//   @syntax   one form of use, shown like a signature; a keyword may have several
//   @console  how the Console (and hs2) differs from a plain script or module
//
// The descriptions are written for this file.

interface __HSKeywords {
    /**
     * Declares an asynchronous function. It always returns a Promise and may use `await` inside.
     * @category async
     * @syntax async function name(parameters) { … }
     * @syntax async (parameters) => expression
     */
    async: never;

    /**
     * Waits for a Promise and gives its fulfilled value; a rejection is thrown as an error.
     * @category async
     * @syntax await promise
     * @console Only inside an `async` function: Console code runs as a script, where `await` at the top level is a syntax error. Wrap it: `(async () => { … })()`.
     */
    await: never;

    /**
     * Leaves the innermost loop or `switch` at once; with a label, the labelled statement.
     * @category control flow
     * @syntax break;
     * @syntax break label;
     */
    break: never;

    /**
     * A branch of a `switch`, taken when its value equals the switch expression (`===`). Execution falls through to the next case unless it ends with `break`.
     * @category control flow
     * @syntax case value:
     */
    case: never;

    /**
     * Handles an error thrown in the preceding `try` block.
     * @category control flow
     * @syntax catch (error) { … }
     * @syntax catch { … }
     */
    catch: never;

    /**
     * Declares a class: a constructor with methods, fields and optional inheritance.
     * @category declaration
     * @syntax class Name { constructor(parameters) { … } method() { … } }
     * @syntax class Name extends Base { … }
     * @console At the top level a class declaration becomes `var Name = class Name { … }`, so running the same code again does not fail.
     */
    class: never;

    /**
     * Declares a block-scoped variable that cannot be assigned again. An object it holds can still be changed.
     * @category declaration
     * @syntax const name = value;
     * @console At the top level `const` becomes `var`, so running the same code again does not fail; the variable can then be reassigned.
     */
    const: never;

    /**
     * The method of a class that sets up a new instance; `new Class(…)` calls it with the arguments.
     * @category class
     * @syntax constructor(parameters) { this.name = value; }
     */
    constructor: never;

    /**
     * Skips the rest of the current loop iteration and goes on with the next one.
     * @category control flow
     * @syntax continue;
     * @syntax continue label;
     */
    continue: never;

    /**
     * Stops at a breakpoint when a debugger is attached; does nothing otherwise.
     * @category debugging
     * @syntax debugger;
     * @console Attach Safari's Web Inspector (Develop menu) to the Hammerspoon context to make it stop.
     */
    debugger: never;

    /**
     * The branch of a `switch` taken when no `case` matches. In a module, `export default` marks the main export.
     * @category control flow
     * @syntax default:
     */
    default: never;

    /**
     * Removes a property from an object. Returns `true` unless the property cannot be removed.
     * @category operator
     * @syntax delete object.property
     * @syntax delete object[key]
     */
    delete: never;

    /**
     * A loop that runs its block first and checks the condition afterwards, so at least once.
     * @category loop
     * @syntax do { … } while (condition);
     */
    do: never;

    /**
     * The branch of an `if` taken when the condition is falsy.
     * @category control flow
     * @syntax if (condition) { … } else { … }
     * @syntax if (condition) { … } else if (other) { … }
     */
    else: never;

    /**
     * Makes values of a module available to other modules.
     * @category module
     * @syntax export const name = value;
     * @syntax export default value;
     * @syntax export { name1, name2 };
     * @console Not available: Console code runs as a script, not as a module, so `export` is a syntax error. Files loaded with `require()` assign to `module.exports` instead.
     */
    export: never;

    /**
     * Makes a class inherit from another class; call `super(…)` in the constructor before using `this`.
     * @category class
     * @syntax class Name extends Base { … }
     */
    extends: never;

    /**
     * The boolean value false.
     * @category literal
     * @syntax false
     */
    false: never;

    /**
     * A block after `try` (and `catch`) that runs in every case: after success, after an error, and after `return`.
     * @category control flow
     * @syntax try { … } finally { … }
     * @syntax try { … } catch (error) { … } finally { … }
     */
    finally: never;

    /**
     * A loop. The classic form has a start, a condition and a step; `for…of` goes through the values of an array or other iterable, `for…in` through the property names of an object.
     * @category loop
     * @syntax for (let i = 0; i < n; i++) { … }
     * @syntax for (const value of iterable) { … }
     * @syntax for (const key in object) { … }
     */
    for: never;

    /**
     * Declares a function. A declaration is available in its whole scope, even before the line it is on.
     * @category declaration
     * @syntax function name(parameters) { … }
     * @syntax function* name(parameters) { … yield value; }
     */
    function: never;

    /**
     * Reads a property through a function, so it is computed on every access. Used in classes and object literals.
     * @category class
     * @syntax get name() { return value; }
     */
    get: never;

    /**
     * Runs a block only when the condition is truthy.
     * @category control flow
     * @syntax if (condition) { … }
     * @syntax if (condition) { … } else { … }
     */
    if: never;

    /**
     * Loads values from another module.
     * @category module
     * @syntax import { name } from "module";
     * @syntax import("module").then((module) => { … })
     * @console Not available: Console code runs as a script, not as a module, so `import … from` is a syntax error. Use `require("path")` instead.
     */
    import: never;

    /**
     * Checks whether an object has a property, its own or inherited. In `for…in` it goes through the property names.
     * @category operator
     * @syntax "key" in object
     * @syntax for (const key in object) { … }
     */
    in: never;

    /**
     * Checks whether an object was made by a class (or inherits from it).
     * @category operator
     * @syntax value instanceof Class
     */
    instanceof: never;

    /**
     * Declares a block-scoped variable that can be assigned again.
     * @category declaration
     * @syntax let name = value;
     * @console At the top level `let` becomes `var`, so running the same code again does not fail.
     */
    let: never;

    /**
     * Creates an object from a class or constructor function.
     * @category operator
     * @syntax new Class(arguments)
     */
    new: never;

    /**
     * The value for "intentionally no value". `typeof null` is "object".
     * @category literal
     * @syntax null
     */
    null: never;

    /**
     * Part of `for…of`: goes through the values of an array, string, Map, Set or other iterable.
     * @category loop
     * @syntax for (const value of iterable) { … }
     */
    of: never;

    /**
     * Ends the function and gives the value back to the caller; without a value, `undefined`.
     * @category control flow
     * @syntax return value;
     * @syntax return;
     */
    return: never;

    /**
     * Writes a property through a function that is called on every assignment. Used in classes and object literals.
     * @category class
     * @syntax set name(value) { … }
     */
    set: never;

    /**
     * Declares a method or field that belongs to the class itself, not to its instances.
     * @category class
     * @syntax static name = value;
     * @syntax static method() { … }
     */
    static: never;

    /**
     * Refers to the parent class: `super(…)` calls its constructor, `super.method()` one of its methods.
     * @category class
     * @syntax super(arguments)
     * @syntax super.method(arguments)
     */
    super: never;

    /**
     * Picks a branch by comparing a value with each `case` (`===`); `default` when none matches.
     * @category control flow
     * @syntax switch (value) { case a: … break; default: … }
     */
    switch: never;

    /**
     * The object the current function was called on. Arrow functions take `this` from where they are written.
     * @category class
     * @syntax this
     */
    this: never;

    /**
     * Raises an error; execution continues in the nearest `catch`.
     * @category control flow
     * @syntax throw new Error("message");
     */
    throw: never;

    /**
     * The boolean value true.
     * @category literal
     * @syntax true
     */
    true: never;

    /**
     * Runs a block and handles an error thrown in it with `catch`, or runs cleanup with `finally`.
     * @category control flow
     * @syntax try { … } catch (error) { … }
     * @syntax try { … } finally { … }
     */
    try: never;

    /**
     * Gives the type of a value as a string: "undefined", "boolean", "number", "bigint", "string", "symbol", "function" or "object".
     * @category operator
     * @syntax typeof value
     */
    typeof: never;

    /**
     * The value of a variable or property that has none; also what a function without `return` gives back.
     * @category literal
     * @syntax undefined
     */
    undefined: never;

    /**
     * Declares a variable that is disposed of (its `[Symbol.dispose]()` called) when the block ends.
     * @category declaration
     * @syntax using resource = value;
     * @console Not supported by the JavaScriptCore Hammerspoon runs on: `using` is a syntax error. Use `try { … } finally { … }` instead.
     */
    using: never;

    /**
     * Declares a variable scoped to the whole function (or global), not to the block.
     * @category declaration
     * @syntax var name = value;
     */
    var: never;

    /**
     * Evaluates an expression and gives `undefined` instead of its value.
     * @category operator
     * @syntax void expression
     */
    void: never;

    /**
     * Repeats the block as long as the condition is truthy; the condition is checked before each run.
     * @category loop
     * @syntax while (condition) { … }
     */
    while: never;

    /**
     * Makes the properties of an object usable as variables inside the block. Not allowed in strict mode and discouraged; use a short variable or destructuring instead.
     * @category scope
     * @syntax with (object) { … }
     */
    with: never;

    /**
     * Pauses a generator function and hands a value to its caller; `yield*` hands over all values of another iterable.
     * @category async
     * @syntax yield value
     * @syntax yield* iterable
     */
    yield: never;
}
