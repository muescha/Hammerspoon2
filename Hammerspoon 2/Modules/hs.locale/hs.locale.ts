//
//  hs.locale.ts
//  Hammerspoon 2
//

"use strict";

namespace hs.locale {
    // Lazily starts the underlying locale-change watcher on the first listener and stops it once
    // the last listener is removed. See Engine/engine.js for LazyWatcherEmitter itself. hs.locale
    // only ever emits one kind of event ("change"), but on/off/once still take an explicit event
    // name for consistency with every other hs.* module-level watcher.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.locale", function() {
        hs.locale._addWatcher(() => {
            hs.locale._watcherEmitter.emit('change');
        });
    }, function() {
        hs.locale._removeWatcher();
    });

    /**
     * Register a listener that fires whenever any of the user's locale settings change.
     * Read `current()` or `details()` inside the listener to inspect the new state.
     * @param event - The event to listen for (the only event this module emits)
     * @param listener - Called with no arguments when locale settings change
     * @example
     * ```js
     * hs.locale.on('change', () => console.log("Locale changed to: " + hs.locale.current()))
     * ```
     */
    export function on(event: "change", listener: () => void): void {
        hs.locale._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered locale change listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onChange = () => console.log("changed")
     * hs.locale.on('change', onChange)
     * // later…
     * hs.locale.off('change', onChange)
     * ```
     */
    export function off(event: "change", listener: () => void): void {
        hs.locale._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once, the next time locale settings change.
     * @param event - The event to listen for
     * @param listener - Called once, then automatically removed
     * @example
     * ```js
     * hs.locale.once('change', () => console.log("First change detected"))
     * ```
     */
    export function once(event: "change", listener: () => void): void {
        hs.locale._watcherEmitter.once(event, listener);
    }
}
