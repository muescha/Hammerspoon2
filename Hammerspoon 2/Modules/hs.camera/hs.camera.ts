"use strict";

namespace hs.camera {
    // Lazily starts the underlying device connect/disconnect watcher on the first listener (for
    // either event) and stops it once the last listener (across both events) is removed. See
    // Engine/engine.js for LazyWatcherEmitter itself.
    /** @internal */
    export const _watcherEmitter = new LazyWatcherEmitter("hs.camera", function() {
        hs.camera._addWatcher((event, camera) => {
            hs.camera._watcherEmitter.emit(event, camera);
        });
    }, function() {
        hs.camera._removeWatcher();
    });

    /**
     * Register a listener for camera device connect/disconnect events.
     * @param event - The event to listen for
     * @param listener - Called with the affected camera when a matching event occurs
     * @example
     * ```js
     * hs.camera.on('connected', camera => console.log("connected: " + camera.name))
     * hs.camera.on('disconnected', camera => console.log("disconnected: " + camera.name))
     * ```
     */
    export function on(event: "connected" | "disconnected", listener: (camera: HSCamera) => void): void {
        hs.camera._watcherEmitter.on(event, listener);
    }

    /**
     * Remove a previously registered camera device event listener.
     * @param event - The event the listener was registered for
     * @param listener - The function originally passed to `on`
     * @example
     * ```js
     * const onConnected = camera => console.log(camera.name)
     * hs.camera.on('connected', onConnected)
     * // later…
     * hs.camera.off('connected', onConnected)
     * ```
     */
    export function off(event: "connected" | "disconnected", listener: (camera: HSCamera) => void): void {
        hs.camera._watcherEmitter.off(event, listener);
    }

    /**
     * Register a listener that fires at most once for a camera device event.
     * @param event - The event to listen for
     * @param listener - Called the next time a matching event occurs, then automatically removed
     * @example
     * ```js
     * hs.camera.once('connected', camera => console.log("First camera connected: " + camera.name))
     * ```
     */
    export function once(event: "connected" | "disconnected", listener: (camera: HSCamera) => void): void {
        hs.camera._watcherEmitter.once(event, listener);
    }

    // Factory for per-camera emitters; called lazily from Swift when the first on()/once() call is
    // made on a camera. A camera only ever has one kind of event (its in-use state changing), so
    // the Swift-side HSCamera.on/off/once pass a fixed internal event name - this factory doesn't
    // need to know anything about that, it just wires up the generic (event, listener) emitter.
    /** @internal */
    export function _makeCameraEmitter(camera: HSCamera): LazyWatcherEmitter {
        return new LazyWatcherEmitter("hs.camera device", function() {
            const started = camera._addWatcher((isInUse: boolean) => {
                // The Swift slot is declared as JSFunction, but holds the emitter this factory returns.
                (camera._watcherEmitter as unknown as LazyWatcherEmitter).emit("change", isInUse);
            });
            if (!started) {
                throw new Error("hs.camera device.on(): Failed to start watcher");
            }
        }, function() {
            camera._removeWatcher();
        });
    }
}
