"use strict";

namespace hs.streamdeck {
    // Lazily starts the underlying IOKit watcher on the first listener (for either event) and stops
    // it once the last listener (across both events) is removed. See Engine/engine.ts for
    // LazyWatcherEmitter itself.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.streamdeck", function() {
        hs.streamdeck._addWatcher((event, device) => {
            hs.streamdeck._watcherEmitter.emit(event, device);
        });
    }, function() {
        hs.streamdeck._removeWatcher();
    });

    /**
     * Register a listener for Stream Deck connect/disconnect events.
     * @param event - The event to listen for
     * @param listener - Called with the affected device when a matching event occurs
     * @example
     * ```js
     * hs.streamdeck.on('connected', device => console.log("connected: " + device.deckType))
     * hs.streamdeck.on('disconnected', device => console.log("disconnected: " + device.deckType))
     * ```
     */
    export function on(event: "connected" | "disconnected", listener: (device: HSStreamDeckDevice) => void): void {
        hs.streamdeck._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered Stream Deck connect/disconnect listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onConnected = device => console.log(device.deckType)
     * hs.streamdeck.on('connected', onConnected)
     * // later…
     * hs.streamdeck.off('connected', onConnected)
     * ```
     */
    export function off(event: "connected" | "disconnected", listener: (device: HSStreamDeckDevice) => void): void {
        hs.streamdeck._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once for a Stream Deck connect/disconnect event.
     * @param event - The event to listen for
     * @param listener - Called the next time a matching event occurs, then automatically removed
     * @example
     * ```js
     * hs.streamdeck.once('connected', device => console.log("First deck seen: " + device.deckType))
     * ```
     */
    export function once(event: "connected" | "disconnected", listener: (device: HSStreamDeckDevice) => void): void {
        hs.streamdeck._watcherEmitter.once(event, listener);
    }
}
