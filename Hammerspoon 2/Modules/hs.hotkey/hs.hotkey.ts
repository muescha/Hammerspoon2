"use strict";

/**
 * The options object for hs.hotkey.bindSpec().
 */
interface HSHotkeySpec {
    /** Modifier keys (e.g. ["cmd", "shift"]) */
    mods: string[];
    /** Key name or character (e.g. "h") */
    key: string;
    /** A description shown as a toast when the hotkey fires */
    message?: string;
    /** Called when the hotkey is pressed */
    pressed?: (() => void) | null;
    /** Called when the hotkey is released */
    released?: (() => void) | null;
    /** Called repeatedly while the hotkey is held down */
    repeat?: (() => void) | null;
}

namespace hs.hotkey {
    /**
     * Bind a hotkey from a single options object. Like hs.hotkey.bind()/create(), but also
     * accepts a `message` and a `repeat` callback. `message` is available on any hotkey (not
     * just ones created via bindSpec()) by setting `.message` directly on the returned object;
     * see hs.hotkey's message property for exactly when it is shown.
     * @param spec - The hotkey to bind and its callbacks
     * @returns A hotkey object, or null if binding failed
     * @example
     * ```js
     * hs.hotkey.bindSpec({
     *     mods: ["cmd"], key: "space", message: "Spotlight-like",
     *     pressed: () => console.log("pressed")
     * })
     * ```
     */
    export function bindSpec(spec: HSHotkeySpec): HSHotkey | null {
        const { mods = [], key, message, pressed = null, released = null, repeat: repeatfn = null } = spec;
        const hk = hs.hotkey.bind(mods, key, pressed, released, repeatfn);
        if (!hk) return null;
        if (message) hk.message = message;
        return hk;
    }
}

/**
 * A modal hotkey group returned by hs.hotkey.createModal(). Hotkeys bound to the modal
 * via bind() are only enabled while the modal is active (i.e. between enter() and exit()).
 */
class HSHotkeyModal {
    /** @internal */
    declare _hotkeys: HSHotkey[];
    /** @internal */
    declare _trigger: HSHotkey | null;
    /** Callback invoked when the modal is entered */
    declare onEnter: (() => void) | null;
    /** Callback invoked when the modal is exited */
    declare onExit: (() => void) | null;
    /** Whether the modal is currently active */
    declare isActive: boolean;

    constructor() {
        this._hotkeys = [];
        this._trigger = null;
        this.onEnter = null;
        this.onExit = null;
        this.isActive = false;
    }

    /**
     * Bind a hotkey to this modal. The hotkey is only enabled while the modal is active.
     * @param mods - Modifier keys for the hotkey (e.g. ["cmd", "shift"])
     * @param key - Key name for the hotkey (e.g. "h")
     * @param onPressed - Called when the hotkey is pressed, or null
     * @param onReleased - Called when the hotkey is released, or null/omitted
     * @param onRepeat - Called repeatedly while the hotkey is held down, or null/omitted
     * @returns This modal, for chaining
     */
    bind(mods: string[], key: string, onPressed: (() => void) | null, onReleased?: (() => void) | null, onRepeat?: (() => void) | null): HSHotkeyModal {
        const hk = hs.hotkey.create(mods, key, onPressed, onReleased, onRepeat);
        if (!hk) return this;
        this._hotkeys.push(hk);
        if (this.isActive) hk.enable();
        return this;
    }

    /**
     * Enter the modal: its trigger (if any) is disabled and its bound hotkeys are enabled.
     * @returns This modal, for chaining
     */
    enter(): HSHotkeyModal {
        if (this.isActive) return this;
        this.isActive = true;
        if (this._trigger) this._trigger.disable();
        for (const hk of this._hotkeys) hk.enable();
        if (typeof this.onEnter === 'function') {
            try { this.onEnter(); } catch(e) { console.error("hs.hotkey modal onEnter error: " + e); }
        }
        console.debug("hs.hotkey: modal entered")
        return this;
    }

    /**
     * Exit the modal: its bound hotkeys are disabled and its trigger (if any) is re-enabled.
     * @returns This modal, for chaining
     */
    exit(): HSHotkeyModal {
        if (!this.isActive) return this;
        this.isActive = false;
        for (const hk of this._hotkeys) hk.disable();
        if (this._trigger) this._trigger.enable();
        if (typeof this.onExit === 'function') {
            try { this.onExit(); } catch(e) { console.error("hs.hotkey modal onExit error: " + e); }
        }
        console.debug("hs.hotkey: modal exited")
        return this;
    }

    /**
     * Destroy the modal, along with its trigger and all hotkeys bound to it.
     */
    destroy(): void {
        this.isActive = false;
        for (const hk of this._hotkeys) hk.destroy();
        this._hotkeys = [];
        if (this._trigger) {
            this._trigger.destroy();
            this._trigger = null;
        }
    }
}

namespace hs.hotkey {
    /**
     * Create a new modal hotkey group, optionally entered via a trigger key combination
     * @param mods - Modifier keys for the trigger hotkey (e.g. ["cmd", "shift"]), or an empty array for no trigger
     * @param key - Key name for the trigger hotkey (e.g. "h"), or an empty string for no trigger
     * @returns A modal object with bind(), enter(), exit(), destroy() methods, isActive property, and onEnter/onExit callbacks
     * @example
     * ```js
     * const m = hs.hotkey.createModal(['cmd'], 'h')
     * m.bind(['shift'], 'j', () => console.log('shift-j pressed'))
     * m.onEnter = () => console.log('modal entered')
     * m.onExit  = () => console.log('modal exited')
     * m.bind([], 'escape', () => m.exit())
     * ```
     */
    export function createModal(mods: string[], key: string): HSHotkeyModal {
        const modal = new HSHotkeyModal();

        if (key !== '') {
            const trigger = hs.hotkey.bind(mods, key, () => modal.enter());
            if (trigger) modal._trigger = trigger;
        }

        return modal;
    }

    /**
     * Create and enable a hotkey that, while held down, displays a list of all currently
     * enabled hotkeys (and their messages, if any) as an on-screen toast.
     * @param mods - Modifier keys for the trigger hotkey (e.g. ["cmd", "shift"])
     * @param key - Key name for the trigger hotkey (e.g. "/")
     * @returns A hotkey object
     * @example
     * ```js
     * hs.hotkey.showHotkeys(["cmd","shift"], "/")
     * ```
     */
    export function showHotkeys(mods: string[], key: string): HSHotkey | null {
        let alert: HSUIAlert | null = null;
        return hs.hotkey.bind(mods, key, () => {
            const lines = hs.hotkey.getHotkeys().map(hk => {
                const label = hk.mods.join('+') + (hk.mods.length ? '+' : '') + hk.key;
                return hk.message ? `${label}: ${hk.message}` : label;
            });
            alert = hs.ui.alert(lines.join('\n')).duration(3600).show();
        }, () => {
            if (alert) {
                alert.close();
                alert = null;
            }
        });
    }
}
