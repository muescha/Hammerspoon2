// hs.pasteboard.js
// JavaScript enhancements for the hs.pasteboard module

"use strict";

namespace hs.pasteboard {
    // Lazily starts the underlying polling timer on the first listener and stops it once the last
    // listener is removed. See Engine/engine.ts for LazyWatcherEmitter itself. The pasteboard only
    // ever emits one kind of event ("change"), but on/off/once still take an explicit event name
    // for consistency with every other hs.* module-level watcher.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.pasteboard", function() {
        // Start the Swift polling timer using the currently configured interval.
        hs.pasteboard._startWatcher(hs.pasteboard.watcherInterval, (changeCount) => {
            hs.pasteboard._watcherEmitter.emit('change', changeCount);
        });
    }, function() {
        hs.pasteboard._stopWatcher();
    });

    /**
     * Register a listener that fires whenever the pasteboard contents change.
     * Because macOS provides no pasteboard change notification API, this is implemented by
     * polling `changeCount` at the interval specified by `watcherInterval`.
     * @param event - The event to listen for (the only event this module emits)
     * @param listener - Called with the new changeCount whenever the pasteboard changes
     * @example
     * ```js
     * hs.pasteboard.on('change', count => console.log("Pasteboard changed:", count))
     * ```
     */
    export function on(event: "change", listener: (changeCount: number) => void): void {
        hs.pasteboard._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered pasteboard change listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onChange = count => console.log(count)
     * hs.pasteboard.on('change', onChange)
     * // later…
     * hs.pasteboard.off('change', onChange)
     * ```
     */
    export function off(event: "change", listener: (changeCount: number) => void): void {
        hs.pasteboard._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once, the next time the pasteboard contents change.
     * @param event - The event to listen for
     * @param listener - Called once, then automatically removed
     * @example
     * ```js
     * hs.pasteboard.once('change', count => console.log("First change:", count))
     * ```
     */
    export function once(event: "change", listener: (changeCount: number) => void): void {
        hs.pasteboard._watcherEmitter.once(event, listener);
    }
}
