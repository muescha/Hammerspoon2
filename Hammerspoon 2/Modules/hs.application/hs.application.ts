//
//  hs.application.js
//  Hammerspoon 2
//
//  Created by Chris Jones on 23/10/2025.
//

"use strict";

namespace hs.application {
    // Lazily starts the underlying NSWorkspace notification watcher on the first listener (for any
    // event) and stops it once the last listener (across all events) is removed. See
    // Engine/engine.js for LazyWatcherEmitter itself.
    export const _watcherEmitter = new LazyWatcherEmitter("hs.application", function() {
        hs.application._addWatcher((event, appObject) => {
            hs.application._watcherEmitter.emit(event, appObject);
        });
    }, function() {
        hs.application._removeWatcher();
    });

    /**
     * Register a listener for application events.
     * @param {"willLaunch" | "didLaunch" | "didTerminate" | "didHide" | "didUnhide" | "didActivate" | "didDeactivate"} event - The event to listen for
     * @param {(app: HSApplication | null) => void} listener - Called when a matching application event occurs
     * @example
     * ```js
     * hs.application.on('didLaunch', app => console.log("launched: " + app.title))
     * hs.application.on('didTerminate', app => console.log("terminated: " + (app && app.title)))
     * ```
     */
    export function on(event, listener) {
        hs.application._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered application event listener.
     * @param {"willLaunch" | "didLaunch" | "didTerminate" | "didHide" | "didUnhide" | "didActivate" | "didDeactivate"} event - The event the listener was registered for
     * @param {(app: HSApplication | null) => void} listener - The function originally passed to `on`
     * @example
     * ```js
     * const onLaunch = app => console.log(app.title)
     * hs.application.on('didLaunch', onLaunch)
     * // later…
     * hs.application.off('didLaunch', onLaunch)
     * ```
     */
    export function off(event, listener) {
        hs.application._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once for an application event.
     * @param {"willLaunch" | "didLaunch" | "didTerminate" | "didHide" | "didUnhide" | "didActivate" | "didDeactivate"} event - The event to listen for
     * @param {(app: HSApplication | null) => void} listener - Called the next time a matching event occurs, then automatically removed
     * @example
     * ```js
     * hs.application.once('didLaunch', app => console.log("First launch seen: " + app.title))
     * ```
     */
    export function once(event, listener) {
        hs.application._watcherEmitter.once(event, listener);
    }
}
