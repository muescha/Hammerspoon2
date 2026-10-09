//
//  hs.usb.ts
//  Hammerspoon 2
//

"use strict";

namespace hs.usb {
    // Lazily starts the underlying IOKit watcher on the first listener (for either event) and stops
    // it once the last listener (across both events) is removed. See Engine/engine.ts for
    // LazyWatcherEmitter itself.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.usb", function() {
        const started = hs.usb._addWatcher((eventType, deviceInfo) => {
            hs.usb._watcherEmitter.emit(eventType, deviceInfo);
        });
        if (!started) {
            throw new Error("hs.usb.on(): Failed to start USB watcher");
        }
    }, function() {
        hs.usb._removeWatcher();
    });

    /**
     * Register a listener for USB device connection and disconnection events.
     * @param event - The event to listen for
     * @param listener - Called when a matching device event occurs
     * @example
     * ```js
     * hs.usb.on('added', device => console.log(device.vendorName + " " + device.productName + " connected"))
     * hs.usb.on('removed', device => console.log(device.vendorName + " " + device.productName + " removed"))
     * ```
     */
    export function on(event: "added" | "removed", listener: (device: {productName: string, vendorName: string, productID: number, vendorID: number, serialNumber?: string, locationID?: number}) => void): void {
        hs.usb._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered USB device event listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onAdded = device => console.log(device.productName)
     * hs.usb.on('added', onAdded)
     * // later…
     * hs.usb.off('added', onAdded)
     * ```
     */
    export function off(event: "added" | "removed", listener: (device: object) => void): void {
        hs.usb._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once for a USB device event.
     * @param event - The event to listen for
     * @param listener - Called the next time a matching device event occurs, then automatically removed
     * @example
     * ```js
     * hs.usb.once('added', device => console.log("First device seen: " + device.productName))
     * ```
     */
    export function once(event: "added" | "removed", listener: (device: object) => void): void {
        hs.usb._watcherEmitter.once(event, listener);
    }
}
