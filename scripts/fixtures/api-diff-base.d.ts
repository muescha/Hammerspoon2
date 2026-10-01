// Fixture for scripts/api-diff.test.js: an excerpt of docs/hammerspoon.d.ts as
// generated on main before the AST pipeline (regex extractor). Do not regenerate;
// the self-test manipulates exactly these declarations.

/**
 * Bridge type for working with colors in JavaScript
 */
declare class HSColor {
    /**
     * Create a color from RGB values
     * @param r Red component (0.0-1.0)
     * @param g Green component (0.0-1.0)
     * @param b Blue component (0.0-1.0)
     * @param a Alpha component (0.0-1.0)
     * @returns An HSColor object
     */
    static rgb(r: number, g: number, b: number, a: number): HSColor;

    /**
     * Create a color from a hex string
     * @param hex Hex string (e.g. "#FF0000" or "FF0000")
     * @returns An HSColor object
     */
    static hex(hex: string): HSColor;

    /**
     * Create a color from a named system color
     * @param name Name of the system color (e.g. "red", "blue", "systemBlue")
     * @returns An HSColor object
     */
    static named(name: string): HSColor;

    /**
     * Update this color's value.
If this color is bound to a UI element, the canvas re-renders automatically.
     * @param value A hex color string (e.g. "#FF0000") or another HSColor object
     */
    set(value: string | HSColor): void;

}

/**
 * Module for interacting with windows
 */
declare namespace hs.window {
    /**
     * Get the currently focused window
     * @returns The focused window, or nil if none
     */
    function focusedWindow(): HSWindow | null;

    /**
     * Get all windows from all applications
     * @returns An array of all windows
     */
    function allWindows(): HSWindow[];

    /**
     * Get all visible (not minimized) windows
     * @returns An array of visible windows
     */
    function visibleWindows(): HSWindow[];

    /**
     * Get windows for a specific application
     * @param app An HSApplication object
     * @returns An array of windows for that application
     */
    function windowsForApp(app: HSApplication): HSWindow[];

    /**
     * Get all windows on a specific screen
     * @param screenIndex The screen index (0 for main screen)
     * @returns An array of windows on that screen
     */
    function windowsOnScreen(screenIndex: number): HSWindow[];

    /**
     * Get the window at a specific screen position
     * @param point An HSPoint containing the coordinates
     * @returns The topmost window at that position, or nil if none
     */
    function windowAtPoint(point: HSPoint): HSWindow | null;

    /**
     * Get ordered windows (front to back)
     * @returns An array of windows in z-order
     */
    function orderedWindows(): HSWindow[];

    /**
     * Capture the current on-screen contents of the window with the given ID.
Requires **Screen Recording** permission.
     * @param id The window's underlying ID (see the `id` property on `hs.window` objects).
     * @param keepTransparency Whether to preserve the window's alpha channel. If `false` (the default), transparent regions are filled with an opaque black background.
     * @returns Resolves with the captured image, or rejects if no window with that ID can be found, or the capture fails.
     */
    function snapshotForID(id: number, keepTransparency?: boolean): Promise<HSImage>;

    /**
     * Find windows by title
Parameter title: The window title to search for. All windows with titles that include this string, will be matched
     * @param title The window title to search for. All windows with titles that include this string, will be matched
     * @returns An array of HSWindow objects with matching titles
     */
    function findByTitle(title: any): HSWindow[];

    /**
     * Get all windows for the current application
     * @returns An array of HSWindow objects
     */
    function currentWindows(): HSWindow[];

    /**
     * Move a window to left half of screen
Parameter win: An HSWindow object
     * @param win An HSWindow object
     * @returns True if the operation was successful, otherwise False
     */
    function moveToLeftHalf(win: any): boolean;

    /**
     * Move a window to right half of screen
Parameter win: An HSWindow object
     * @param win An HSWindow object
     * @returns True if the operation was successful, otherwise False
     */
    function moveToRightHalf(win: any): boolean;

    /**
     * Maximize a window
Parameter win: An HSWindow object
     * @param win An HSWindow object
     * @returns True if the operation was successful, otherwise false
     */
    function maximize(win: any): boolean;

    /**
     * A list of bundle identifiers to ignore when fetching a list of all windows
     */
    let allWindowsIgnore: string[];

}

/**
 * Object representing a window. You should not instantiate these directly, but rather, use the methods in hs.window to create them for you.
Note that this type uses private macOS APIs
 */
declare class HSWindow {
    /**
     * Focus this window
     * @returns true if successful
     */
    focus(): boolean;

    /**
     * Minimize this window
     * @returns true if successful
     */
    minimize(): boolean;

    /**
     * Unminimize this window
     * @returns true if successful
     */
    unminimize(): boolean;

    /**
     * Raise this window to the front
     * @returns true if successful
     */
    raise(): boolean;

    /**
     * Toggle fullscreen mode
     * @returns true if successful
     */
    toggleFullscreen(): boolean;

    /**
     * Close this window
     * @returns true if successful
     */
    close(): boolean;

    /**
     * Center the window on the screen
     */
    centerOnScreen(): void;

    /**
     * Capture the current on-screen contents of this window as an image.
Requires **Screen Recording** permission.
     * @param keepTransparency Whether to preserve the window's alpha channel. If `false` (the default), transparent regions are filled with an opaque black background.
     * @returns Resolves with the captured image, or rejects if the capture fails (e.g. permission denied, or the window could no longer be located).
     */
    snapshot(keepTransparency?: boolean): Promise<HSImage>;

    /**
     * Get the underlying AXElement
     * @returns The accessibility element for this window
     */
    axElement(): HSAXElement;

    /**
     * The window's title
     */
    readonly title: string | null;

    /**
     * The application that owns this window
     */
    readonly application: HSApplication | null;

    /**
     * The process ID of the application that owns this window
     */
    readonly pid: number;

    /**
     * The window's underlying ID.
A value of 0 or -1 likely means no window ID could be determined.
     */
    readonly id: number;

    /**
     * Whether the window is minimized
     */
    isMinimized: boolean;

    /**
     * Whether the window is visible (not minimized or hidden)
     */
    readonly isVisible: boolean;

    /**
     * Whether the window is focused
     */
    readonly isFocused: boolean;

    /**
     * Whether the window is fullscreen
     */
    isFullscreen: boolean;

    /**
     * Whether the window is standard (has a titlebar)
     */
    readonly isStandard: boolean;

    /**
     * The window's position on screen {x: Int, y: Int}
     */
    position: HSPoint | null;

    /**
     * The window's size {w: Int, h: Int}
     */
    size: HSSize | null;

    /**
     * The window's frame {x: Int, y: Int, w: Int, h: Int}
     */
    frame: HSRect | null;

    /**
     * The screen that contains the largest portion of this window.
     */
    readonly screen: HSScreen | null;

}
