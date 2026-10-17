// Descriptions of the keywords for the Console's completion while the Console's input is
// TypeScript (`console.ts` in TypeScriptLanguageService.swift): the JavaScript keywords of
// jskeywords.d.ts, with notes for TypeScript input, and the keywords only TypeScript has.
// The language service loads `<ext>keywords.d.ts` for the input's extension; this file waits
// for a TypeScript mode of the Console, whose input TypeScript compiles before it runs.
//
// See jskeywords.d.ts for how the file works. `package` has no entry: it is reserved, without
// a use, in TypeScript too.
//
// Tags:
//   @syntax   one form of use, shown like a signature; a keyword may have several
//   @console  how the Console (and hs2) differs from a plain script or module
//
// The descriptions are written for this file.

interface __HSKeywords {
    /**
     * Marks a class that can't be instantiated, only extended, or a member a subclass has to implement.
     * @syntax abstract class Name { abstract method(): void; }
     */
    abstract: never;

    /**
     * Declares a class field with a generated getter and setter (an auto-accessor).
     * @syntax accessor name = value;
     */
    accessor: never;

    /**
     * The type that turns type checking off: any value, any use.
     * @syntax let value: any
     */
    any: never;

    /**
     * Tells the type checker to treat a value as another type; nothing is checked or converted at runtime.
     * @syntax value as Type
     * @syntax value as const
     */
    as: never;

    /**
     * In a function's return type: the function throws unless the condition holds, so the type checker narrows the argument afterwards.
     * @syntax function check(value: unknown): asserts value is string { … }
     */
    asserts: never;

    /**
     * Declares an asynchronous function. It always returns a Promise and may use `await` inside.
     * @syntax async function name(parameters) { … }
     * @syntax async (parameters) => expression
     */
    async: never;

    /**
     * Waits for a Promise and gives its fulfilled value; a rejection is thrown as an error.
     * @syntax await promise
     * @console Only inside an `async` function: the compiled Console code runs as a script, where `await` at the top level is a syntax error. Wrap it: `(async () => { … })()`.
     */
    await: never;

    /**
     * The type of whole numbers of any size (`10n`).
     * @syntax let big: bigint = 10n
     */
    bigint: never;

    /**
     * The type of `true` and `false`.
     * @syntax let flag: boolean
     */
    boolean: never;

    /**
     * Leaves the innermost loop or `switch` at once; with a label, the labelled statement.
     * @syntax break;
     * @syntax break label;
     */
    break: never;

    /**
     * A branch of a `switch`, taken when its value equals the switch expression (`===`). Execution falls through to the next case unless it ends with `break`.
     * @syntax case value:
     */
    case: never;

    /**
     * Handles an error thrown in the preceding `try` block.
     * @syntax catch (error) { … }
     * @syntax catch { … }
     */
    catch: never;

    /**
     * Declares a class: a constructor with methods, fields and optional inheritance.
     * @syntax class Name { constructor(parameters) { … } method() { … } }
     * @syntax class Name extends Base { … }
     * @console At the top level a class declaration becomes `var Name = class Name { … }`, so running the same code again does not fail.
     */
    class: never;

    /**
     * Declares a block-scoped variable that cannot be assigned again. An object it holds can still be changed.
     * @syntax const name = value;
     * @console At the top level `const` becomes `var`, so running the same code again does not fail; the variable can then be reassigned.
     */
    const: never;

    /**
     * The method of a class that sets up a new instance; `new Class(…)` calls it with the arguments.
     * @syntax constructor(parameters) { this.name = value; }
     */
    constructor: never;

    /**
     * Skips the rest of the current loop iteration and goes on with the next one.
     * @syntax continue;
     * @syntax continue label;
     */
    continue: never;

    /**
     * Stops at a breakpoint when a debugger is attached; does nothing otherwise.
     * @syntax debugger;
     * @console Attach Safari's Web Inspector (Develop menu) to the Hammerspoon context to make it stop.
     */
    debugger: never;

    /**
     * Describes something that exists at runtime without creating it, for the type checker only.
     * @syntax declare const name: Type;
     * @syntax declare function name(parameters): Type;
     */
    declare: never;

    /**
     * The branch of a `switch` taken when no `case` matches. In a module, `export default` marks the main export.
     * @syntax default:
     */
    default: never;

    /**
     * Removes a property from an object. Returns `true` unless the property cannot be removed.
     * @syntax delete object.property
     * @syntax delete object[key]
     */
    delete: never;

    /**
     * A loop that runs its block first and checks the condition afterwards, so at least once.
     * @syntax do { … } while (condition);
     */
    do: never;

    /**
     * The branch of an `if` taken when the condition is falsy.
     * @syntax if (condition) { … } else { … }
     * @syntax if (condition) { … } else if (other) { … }
     */
    else: never;

    /**
     * Declares a set of named constants; TypeScript turns it into an object.
     * @syntax enum Color { Red = "red", Green = "green" }
     */
    enum: never;

    /**
     * Makes values of a module available to other modules.
     * @syntax export const name = value;
     * @syntax export default value;
     * @syntax export { name1, name2 };
     * @console Not available: the compiled Console code runs as a script, not as a module, so `export` is a syntax error. Files loaded with `require()` assign to `module.exports` instead.
     */
    export: never;

    /**
     * Makes a class inherit from another class; call `super(…)` in the constructor before using `this`.
     * @syntax class Name extends Base { … }
     */
    extends: never;

    /**
     * The boolean value false.
     * @syntax false
     */
    false: never;

    /**
     * A block after `try` (and `catch`) that runs in every case: after success, after an error, and after `return`.
     * @syntax try { … } finally { … }
     * @syntax try { … } catch (error) { … } finally { … }
     */
    finally: never;

    /**
     * A loop. The classic form has a start, a condition and a step; `for…of` goes through the values of an array or other iterable, `for…in` through the property names of an object.
     * @syntax for (let i = 0; i < n; i++) { … }
     * @syntax for (const value of iterable) { … }
     * @syntax for (const key in object) { … }
     */
    for: never;

    /**
     * Declares a function. A declaration is available in its whole scope, even before the line it is on.
     * @syntax function name(parameters) { … }
     * @syntax function* name(parameters) { … yield value; }
     */
    function: never;

    /**
     * Reads a property through a function, so it is computed on every access. Used in classes and object literals.
     * @syntax get name() { return value; }
     */
    get: never;

    /**
     * Runs a block only when the condition is truthy.
     * @syntax if (condition) { … }
     * @syntax if (condition) { … } else { … }
     */
    if: never;

    /**
     * Makes the type checker verify that a class has everything an interface requires.
     * @syntax class Name implements Interface { … }
     */
    implements: never;

    /**
     * Loads values from another module.
     * @syntax import { name } from "module";
     * @syntax import("module").then((module) => { … })
     * @console Not available: the compiled Console code runs as a script, not as a module, so `import … from` is a syntax error. Use `require("path")` instead.
     */
    import: never;

    /**
     * Checks whether an object has a property, its own or inherited. In `for…in` it goes through the property names.
     * @syntax "key" in object
     * @syntax for (const key in object) { … }
     */
    in: never;

    /**
     * In a conditional type: names a type to be worked out from the matched type.
     * @syntax type Element<T> = T extends (infer U)[] ? U : never
     */
    infer: never;

    /**
     * Checks whether an object was made by a class (or inherits from it).
     * @syntax value instanceof Class
     */
    instanceof: never;

    /**
     * Declares the shape of an object: its properties and methods, for the type checker only.
     * @syntax interface Name { property: Type; method(): Type; }
     */
    interface: never;

    /**
     * The union of a type's property names.
     * @syntax type Keys = keyof Type
     */
    keyof: never;

    /**
     * Declares a block-scoped variable that can be assigned again.
     * @syntax let name = value;
     * @console At the top level `let` becomes `var`, so running the same code again does not fail.
     */
    let: never;

    /**
     * An older name for `namespace`; also `declare module "name" { … }` to describe a module.
     * @syntax declare module "name" { … }
     */
    module: never;

    /**
     * Groups declarations under one name; TypeScript turns it into an object.
     * @syntax namespace Name { export const value = 1; }
     */
    namespace: never;

    /**
     * The type of no value at all: a function that never returns, or a case that can't happen.
     * @syntax function fail(message: string): never { throw new Error(message); }
     */
    never: never;

    /**
     * Creates an object from a class or constructor function.
     * @syntax new Class(arguments)
     */
    new: never;

    /**
     * The value for "intentionally no value". `typeof null` is "object".
     * @syntax null
     */
    null: never;

    /**
     * The type of all numbers, whole and fractional.
     * @syntax let count: number
     */
    number: never;

    /**
     * The type of any value that isn't a primitive (string, number, boolean, …).
     * @syntax let value: object
     */
    object: never;

    /**
     * Part of `for…of`: goes through the values of an array, string, Map, Set or other iterable.
     * @syntax for (const value of iterable) { … }
     */
    of: never;

    /**
     * Marks a method that replaces one of the base class; the type checker reports it when there is none.
     * @syntax override method() { … }
     */
    override: never;

    /**
     * A class member only the class itself may use; checked by the type checker, not at runtime (use `#name` for that).
     * @syntax private name: Type
     */
    private: never;

    /**
     * A class member the class and its subclasses may use; checked by the type checker only.
     * @syntax protected name: Type
     */
    protected: never;

    /**
     * A class member anyone may use, the default. In a constructor's parameters it also declares the field.
     * @syntax constructor(public name: Type) {}
     */
    public: never;

    /**
     * A property or array that can't be assigned to after it is set; checked by the type checker only.
     * @syntax readonly name: Type
     * @syntax readonly Type[]
     */
    readonly: never;

    /**
     * Ends the function and gives the value back to the caller; without a value, `undefined`.
     * @syntax return value;
     * @syntax return;
     */
    return: never;

    /**
     * Checks that a value fits a type without changing the type inferred for it.
     * @syntax value satisfies Type
     */
    satisfies: never;

    /**
     * Writes a property through a function that is called on every assignment. Used in classes and object literals.
     * @syntax set name(value) { … }
     */
    set: never;

    /**
     * Declares a method or field that belongs to the class itself, not to its instances.
     * @syntax static name = value;
     * @syntax static method() { … }
     */
    static: never;

    /**
     * The type of text.
     * @syntax let name: string
     */
    string: never;

    /**
     * Refers to the parent class: `super(…)` calls its constructor, `super.method()` one of its methods.
     * @syntax super(arguments)
     * @syntax super.method(arguments)
     */
    super: never;

    /**
     * Picks a branch by comparing a value with each `case` (`===`); `default` when none matches.
     * @syntax switch (value) { case a: … break; default: … }
     */
    switch: never;

    /**
     * The type of `Symbol()` values; `unique symbol` for one specific symbol.
     * @syntax let key: symbol
     */
    symbol: never;

    /**
     * The object the current function was called on. Arrow functions take `this` from where they are written.
     * @syntax this
     */
    this: never;

    /**
     * Raises an error; execution continues in the nearest `catch`.
     * @syntax throw new Error("message");
     */
    throw: never;

    /**
     * The boolean value true.
     * @syntax true
     */
    true: never;

    /**
     * Runs a block and handles an error thrown in it with `catch`, or runs cleanup with `finally`.
     * @syntax try { … } catch (error) { … }
     * @syntax try { … } finally { … }
     */
    try: never;

    /**
     * Gives a type a name (a type alias).
     * @syntax type Name = Type
     * @syntax type Callback = (value: string) => void
     */
    type: never;

    /**
     * Gives the type of a value as a string: "undefined", "boolean", "number", "bigint", "string", "symbol", "function" or "object".
     * @syntax typeof value
     */
    typeof: never;

    /**
     * The value of a variable or property that has none; also what a function without `return` gives back.
     * @syntax undefined
     */
    undefined: never;

    /**
     * In `unique symbol`: the type of one specific symbol constant.
     * @syntax declare const key: unique symbol
     */
    unique: never;

    /**
     * The type of any value that has to be checked before use; the safe counterpart of `any`.
     * @syntax let value: unknown
     */
    unknown: never;

    /**
     * Declares a variable that is disposed of (its `[Symbol.dispose]()` called) when the block ends.
     * @syntax using resource = value;
     * @console TypeScript compiles it, but the JavaScriptCore Hammerspoon runs on has no `Symbol.dispose`, so it fails at runtime. Use `try { … } finally { … }` instead.
     */
    using: never;

    /**
     * Declares a variable scoped to the whole function (or global), not to the block.
     * @syntax var name = value;
     */
    var: never;

    /**
     * Evaluates an expression and gives `undefined` instead of its value.
     * @syntax void expression
     */
    void: never;

    /**
     * Repeats the block as long as the condition is truthy; the condition is checked before each run.
     * @syntax while (condition) { … }
     */
    while: never;

    /**
     * Makes the properties of an object usable as variables inside the block. Not allowed in strict mode and discouraged; use a short variable or destructuring instead.
     * @syntax with (object) { … }
     */
    with: never;

    /**
     * Pauses a generator function and hands a value to its caller; `yield*` hands over all values of another iterable.
     * @syntax yield value
     * @syntax yield* iterable
     */
    yield: never;
}
