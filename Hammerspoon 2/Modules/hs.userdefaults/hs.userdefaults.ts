// hs.userdefaults.js
// JavaScript enhancements for the hs.userdefaults module

"use strict";

namespace hs.userdefaults {
    // Lazily starts a KVO observer for a given key on its first listener, and stops it once the
    // last listener for that key is removed. Unlike LazyWatcherEmitter (used by e.g. hs.usb), each
    // key's native watcher here is entirely independent of every other key's - see
    // Engine/engine.js for KeyedLazyWatcherEmitter.
    export const _watcherEmitter = new KeyedLazyWatcherEmitter("hs.userdefaults", function(key) {
        hs.userdefaults._addWatcher(key, (k, newValue) => {
            hs.userdefaults._watcherEmitter.emit(k, newValue);
        });
    }, function(key) {
        hs.userdefaults._removeWatcher(key);
    });

    /**
     * Watch a key for changes.
     * @param {string} key - The name of the setting to watch
     * @param {(newValue: any) => void} listener - Called with the new value whenever this key changes
     * @example
     * ```js
     * hs.userdefaults.on("username", (newValue) => {
     *     console.log("username changed to " + newValue)
     * })
     * ```
     */
    export function on(key, listener) {
        hs.userdefaults._watcherEmitter.on(key, listener);
    }

    /**
     * Remove a previously registered watcher.
     * @param {string} key - The name of the setting originally passed to `on`
     * @param {(newValue: any) => void} listener - The function originally passed to `on`
     * @example
     * ```js
     * hs.userdefaults.off("username", myHandler)
     * ```
     */
    export function off(key, listener) {
        hs.userdefaults._watcherEmitter.off(key, listener);
    }

    /**
     * Register a listener that fires at most once for changes to a key.
     * @param {string} key - The name of the setting to watch
     * @param {(newValue: any) => void} listener - Called once, then automatically removed
     * @example
     * ```js
     * hs.userdefaults.once("username", (newValue) => console.log("First change:", newValue))
     * ```
     */
    export function once(key, listener) {
        hs.userdefaults._watcherEmitter.once(key, listener);
    }
}
