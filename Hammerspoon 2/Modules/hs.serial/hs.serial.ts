//
//  hs.serial.js
//  Hammerspoon 2
//

"use strict";

namespace hs.serial {
    // Lazily starts the underlying IOKit watcher on the first listener (for either event) and stops
    // it once the last listener (across both events) is removed. See Engine/engine.js for
    // LazyWatcherEmitter itself.
    export const _watcherEmitter = new LazyWatcherEmitter("hs.serial", function() {
        const started = hs.serial._addWatcher((eventType, portInfo) => {
            hs.serial._watcherEmitter.emit(eventType, portInfo);
        });
        if (!started) {
            throw new Error("hs.serial.on(): Failed to start serial port watcher");
        }
    }, function() {
        hs.serial._removeWatcher();
    });

    /**
     * Register a listener for serial port connection and disconnection events.
     * @param {"added" | "removed"} event - The event to listen for
     * @param {(port: {name: string, path: string}) => void} listener - Called when a matching serial port event occurs
     * @example
     * ```js
     * hs.serial.on('added', port => console.log("connected: " + port.name))
     * hs.serial.on('removed', port => console.log("removed: " + port.name))
     * ```
     */
    export function on(event, listener) {
        hs.serial._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered serial port event listener.
     * @param {"added" | "removed"} event - The event the listener was registered for
     * @param {(port: object) => void} listener - The function originally passed to `on`
     * @example
     * ```js
     * const onAdded = port => console.log(port.name)
     * hs.serial.on('added', onAdded)
     * // later…
     * hs.serial.off('added', onAdded)
     * ```
     */
    export function off(event, listener) {
        hs.serial._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once for a serial port event.
     * @param {"added" | "removed"} event - The event to listen for
     * @param {(port: object) => void} listener - Called the next time a matching event occurs, then automatically removed
     * @example
     * ```js
     * hs.serial.once('added', port => console.log("First port seen: " + port.name))
     * ```
     */
    export function once(event, listener) {
        hs.serial._watcherEmitter.once(event, listener);
    }
}
