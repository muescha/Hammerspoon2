//
//  hs.wifi.ts
//  Hammerspoon 2
//

"use strict";

namespace hs.wifi {
    // Each of hs.wifi's 8 event types is an independent native CoreWLAN registration - a per-event
    // native resource, not one shared stream - so this uses KeyedLazyWatcherEmitter (see
    // Engine/engine.ts), the same shape as hs.userdefaults. _addWatcher returns false if CoreWLAN
    // registration failed (e.g. no Wi-Fi hardware present), in which case the listener is not
    // recorded.
    /** @internal */
    export const _watcherEmitter = new KeyedLazyWatcherEmitter("hs.wifi", function(event) {
        return hs.wifi._addWatcher(event, (info) => {
            hs.wifi._watcherEmitter.emit(event, info);
        });
    }, function(event) {
        hs.wifi._removeWatcher(event);
    });

    /**
     * Register a listener for a Wi-Fi interface event.
     * Info keys by event:
     *  - `"ssidChange"`, `"bssidChange"`, `"countryCodeChange"`, `"linkChange"`, `"modeChange"`, `"powerChange"`, `"scanCacheUpdated"`: `interface: string`
     *  - `"linkQualityChange"`: `interface: string`, `rssi: number`, `transmitRate: number`
     * @param event - The event to listen for
     * @param listener - Called with an info dictionary describing the event; see the keys listed above
     * @example
     * ```js
     * hs.wifi.on('ssidChange', info => console.log("SSID changed on " + info.interface))
     * hs.wifi.on('linkQualityChange', info => console.log(info.interface + ": " + info.rssi + " dBm"))
     * ```
     */
    export function on(event: "ssidChange" | "bssidChange" | "countryCodeChange" | "linkChange" | "linkQualityChange" | "modeChange" | "powerChange" | "scanCacheUpdated", listener: (info: Record<string, any>) => void): void {
        hs.wifi._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered Wi-Fi event listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onSsidChange = info => console.log(info)
     * hs.wifi.on('ssidChange', onSsidChange)
     * // later…
     * hs.wifi.off('ssidChange', onSsidChange)
     * ```
     */
    export function off(event: "ssidChange" | "bssidChange" | "countryCodeChange" | "linkChange" | "linkQualityChange" | "modeChange" | "powerChange" | "scanCacheUpdated", listener: (info: Record<string, any>) => void): void {
        hs.wifi._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once for a Wi-Fi interface event.
     * @param event - The event to listen for
     * @param listener - Called once, then automatically removed
     * @example
     * ```js
     * hs.wifi.once('ssidChange', info => console.log("First SSID change: " + info.interface))
     * ```
     */
    export function once(event: "ssidChange" | "bssidChange" | "countryCodeChange" | "linkChange" | "linkQualityChange" | "modeChange" | "powerChange" | "scanCacheUpdated", listener: (info: Record<string, any>) => void): void {
        hs.wifi._watcherEmitter.once(event, listener);
    }
}
