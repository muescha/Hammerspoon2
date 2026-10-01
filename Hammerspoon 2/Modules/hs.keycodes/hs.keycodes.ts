//
//  hs.keycodes.js
//  Hammerspoon 2
//

"use strict";

namespace hs.keycodes {
    // Lazily starts the underlying input-source-change watcher on the first listener and stops it
    // once the last listener is removed. See Engine/engine.js for LazyWatcherEmitter itself.
    // hs.keycodes only ever emits one kind of event ("change"), but on/off/once still take an
    // explicit event name for consistency with every other hs.* module-level watcher.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.keycodes", function() {
        hs.keycodes._addWatcher(() => {
            hs.keycodes._watcherEmitter.emit('change');
        });
    }, function() {
        hs.keycodes._removeWatcher();
    });

    /**
     * Register a listener that fires whenever the keyboard input source changes.
     * Read `currentLayout()`, `currentSourceID()`, or `map` inside the listener to inspect the new
     * state.
     * @param event - The event to listen for (the only event this module emits)
     * @param listener - Called with no arguments when the input source changes
     * @example
     * ```js
     * hs.keycodes.on('change', () => console.log("Now using: " + hs.keycodes.currentLayout()))
     * ```
     */
    export function on(event: "change", listener: () => void): void {
        hs.keycodes._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered input source change listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onChange = () => console.log("changed")
     * hs.keycodes.on('change', onChange)
     * // later…
     * hs.keycodes.off('change', onChange)
     * ```
     */
    export function off(event: "change", listener: () => void): void {
        hs.keycodes._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once, the next time the keyboard input source changes.
     * @param event - The event to listen for
     * @param listener - Called once, then automatically removed
     * @example
     * ```js
     * hs.keycodes.once('change', () => console.log("First change detected"))
     * ```
     */
    export function once(event: "change", listener: () => void): void {
        hs.keycodes._watcherEmitter.once(event, listener);
    }
}
