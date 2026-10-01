//
//  hs.screen.js
//  Hammerspoon 2
//

"use strict";

namespace hs.screen {
    // Lazily starts the underlying display-configuration-change watcher on the first listener and
    // stops it once the last listener is removed. See Engine/engine.js for LazyWatcherEmitter itself.
    // hs.screen only ever emits one kind of event ("change"), but on/off/once still take an explicit
    // event name for consistency with every other hs.* module-level watcher.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.screen", function() {
        hs.screen._addWatcher(() => {
            hs.screen._watcherEmitter.emit('change');
        });
    }, function() {
        hs.screen._removeWatcher();
    });

    /**
     * Register a listener that fires whenever the display configuration changes — monitors
     * connected/disconnected displays, resolution or arrangement changes, or the menu bar moving
     * to a different display.
     * @param event - The event to listen for (the only event this module emits)
     * @param listener - Called with no arguments when the display configuration changes; call all()/main()/primary() inside it to inspect the new configuration
     * @example
     * ```js
     * hs.screen.on('change', () => console.log("Screens changed, now: " + hs.screen.all().length))
     * ```
     */
    export function on(event: "change", listener: () => void): void {
        hs.screen._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered display-configuration listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onChange = () => console.log("screens changed")
     * hs.screen.on('change', onChange)
     * // later…
     * hs.screen.off('change', onChange)
     * ```
     */
    export function off(event: "change", listener: () => void): void {
        hs.screen._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once, the next time the display configuration changes.
     * @param event - The event to listen for
     * @param listener - Called once, then automatically removed
     * @example
     * ```js
     * hs.screen.once('change', () => console.log("First change detected"))
     * ```
     */
    export function once(event: "change", listener: () => void): void {
        hs.screen._watcherEmitter.once(event, listener);
    }
}
