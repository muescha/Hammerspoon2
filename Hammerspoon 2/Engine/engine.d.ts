// Declarations for the globals that Engine/engine.js defines for the JavaScript enhancements
// (Modules/<mod>/hs.<mod>.ts). Used only to type-check the enhancements; not part of the
// public API in docs/hammerspoon.d.ts.

/** @internal */
type HSEventListener = (...args: any[]) => void;

/** @internal */
declare class EventEmitter {
    events: Record<string, HSEventListener[]>;
    on(event: string, listener: HSEventListener): void;
    removeListener(event: string, listener: HSEventListener): void;
    emit(event: string, ...args: Parameters<HSEventListener>): void;
    off(event: string, listener: HSEventListener): void;
    once(event: string, listener: HSEventListener): this;
}

/**
 * Starts one native watcher when the first listener for any event is added and stops it when
 * the last listener across all events is removed. `start` throws if the watcher can't start.
 * @internal
 */
declare class LazyWatcherEmitter extends EventEmitter {
    constructor(label: string, start: () => void, stop: () => void);
    on(event: string, listener: HSEventListener): this;
    removeListener(event: string, listener: HSEventListener): this;
}

/**
 * Like LazyWatcherEmitter, but starts and stops a native watcher per event name. `start`
 * returns false if the native registration failed.
 * @internal
 */
declare class KeyedLazyWatcherEmitter extends EventEmitter {
    constructor(label: string, start: (event: string) => boolean | void, stop: (event: string) => void);
    on(event: string, listener: HSEventListener): this;
    removeListener(event: string, listener: HSEventListener): this;
}
