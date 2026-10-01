// hs.window.js
// JavaScript enhancements for the hs.window module
//
// The functions/objects below are assigned onto properties that hs.window (HSWindowModule)
// pre-declares in Swift. That's required, not stylistic: JavaScriptCore drops dynamically-added
// properties on a JSExport-wrapped object the first time it garbage collects that object's JS
// wrapper. Pre-declared @objc properties are real Swift-retained storage, so they survive GC.
// See issue #185.

namespace hs.window {
    // Convenience function to get the focused window
    // (alias for the module method)
    export const focused = hs.window.focusedWindow;

    // Filter windows by title
    /**
     * Find windows by title
     * @param title - The window title to search for. All windows with titles that include this string, will be matched
     * @returns An array of HSWindow objects with matching titles
     */
    export function findByTitle(title: string): HSWindow[] {
        return hs.window.allWindows().filter(win => {
            return win.title && win.title.includes(title);
        });
    }

    // Get windows for the current application
    /**
     * Get all windows for the current application
     * @returns An array of HSWindow objects
     */
    export function currentWindows(): HSWindow[] {
        const app = hs.application.frontmost();
        if (!app) {
            return [];
        }
        // @ts-expect-error windowsForApp() takes an HSApplication, not a pid (behaviour unchanged here)
        return hs.window.windowsForApp(app.pid);
    }

    // Get the usable frame of the screen a window is on, falling back to the main screen.
    function screenFrameFor(win: HSWindow): HSRect | null {
        const screen = (win && win.screen) || hs.screen.main();
        return screen ? screen.frame : null;
    }

    /**
     * Move a window to left half of screen
     * @param win - An HSWindow object
     * @returns True if the operation was successful, otherwise False
     */
    export function moveToLeftHalf(win?: HSWindow | null): boolean {
        win = win || hs.window.focusedWindow();
        if (!win) {
            return false;
        }

        const screenFrame = screenFrameFor(win);
        if (!screenFrame) {
            return false;
        }

        // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
        return win.setFrame(screenFrame.x, screenFrame.y, Math.floor(screenFrame.w / 2), screenFrame.h);
    }

    /**
     * Move a window to right half of screen
     * @param win - An HSWindow object
     * @returns True if the operation was successful, otherwise False
     */
    export function moveToRightHalf(win?: HSWindow | null): boolean {
        win = win || hs.window.focusedWindow();
        if (!win) {
            return false;
        }

        const screenFrame = screenFrameFor(win);
        if (!screenFrame) {
            return false;
        }

        const halfWidth = Math.floor(screenFrame.w / 2);
        // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
        return win.setFrame(screenFrame.x + halfWidth, screenFrame.y, halfWidth, screenFrame.h);
    }

    /**
     * Maximize a window
     * @param win - An HSWindow object
     * @returns True if the operation was successful, otherwise false
     */
    export function maximize(win?: HSWindow | null): boolean {
        win = win || hs.window.focusedWindow();
        if (!win) {
            return false;
        }

        const screenFrame = screenFrameFor(win);
        if (!screenFrame) {
            return false;
        }

        // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
        return win.setFrame(screenFrame.x, screenFrame.y, screenFrame.w, screenFrame.h);
    }

    // Cycle through windows
    // FIXME: This seems kinda lame, and can only be called by one function at a time. Decide if we want this, most likely remove it.
    /** @internal */
    export const cycleWindows = (function() {
        let cycleIndex = 0;

        return function(): void {
            const windows = hs.window.orderedWindows().filter(w => w.isVisible);
            if (windows.length === 0) {
                return;
            }

            cycleIndex = (cycleIndex + 1) % windows.length;
            windows[cycleIndex].focus();
        };
    })();

    /** Grid dimensions for `grid.setGrid()`. */
    export interface GridSpec {
        /** Number of rows the screen is divided into. */
        rows: number;
        /** Number of columns the screen is divided into. */
        cols: number;
    }

    /** A cell (and its span) within a {@link GridSpec}. */
    export interface GridCell {
        /** Zero-based row index of the cell's top-left corner. */
        row: number;
        /** Zero-based column index of the cell's top-left corner. */
        col: number;
        /** How many rows the window spans. */
        rowSpan: number;
        /** How many columns the window spans. */
        colSpan: number;
    }

    /** A tiling preset: moves `win` (default: the focused window) and reports success. */
    export type TilingPreset = (win?: HSWindow | null) => boolean;

    // FIXME: Everything below this seems dumb and out of place. Figure out what to do about submodules, since that isn't a concept we've introduced so far.
    // Window grid functionality
    export const grid: { setGrid(win: HSWindow | null | undefined, grid: GridSpec, cell: GridCell): boolean } = {
        // Set window to occupy a grid position
        // grid is {rows: N, cols: M}
        // cell is {row: Y, col: X, rowSpan: H, colSpan: W}
        setGrid: function(win, grid, cell) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            const cellWidth = Math.floor(screenFrame.w / grid.cols);
            const cellHeight = Math.floor(screenFrame.h / grid.rows);

            const x = screenFrame.x + cell.col * cellWidth;
            const y = screenFrame.y + cell.row * cellHeight;
            const w = cell.colSpan * cellWidth;
            const h = cell.rowSpan * cellHeight;

            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(x, y, w, h);
        }
    };

    // Window tiling presets
    export const tiling: Record<"left" | "right" | "top" | "bottom" | "topLeft" | "topRight" | "bottomLeft" | "bottomRight", TilingPreset> = {
        left: function(win) {
            return hs.window.moveToLeftHalf(win);
        },

        right: function(win) {
            return hs.window.moveToRightHalf(win);
        },

        top: function(win) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(screenFrame.x, screenFrame.y, screenFrame.w, Math.floor(screenFrame.h / 2));
        },

        bottom: function(win) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            const halfHeight = Math.floor(screenFrame.h / 2);
            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(screenFrame.x, screenFrame.y + halfHeight, screenFrame.w, halfHeight);
        },

        topLeft: function(win) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(screenFrame.x, screenFrame.y, Math.floor(screenFrame.w / 2), Math.floor(screenFrame.h / 2));
        },

        topRight: function(win) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            const halfWidth = Math.floor(screenFrame.w / 2);
            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(screenFrame.x + halfWidth, screenFrame.y, halfWidth, Math.floor(screenFrame.h / 2));
        },

        bottomLeft: function(win) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            const halfHeight = Math.floor(screenFrame.h / 2);
            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(screenFrame.x, screenFrame.y + halfHeight, Math.floor(screenFrame.w / 2), halfHeight);
        },

        bottomRight: function(win) {
            win = win || hs.window.focusedWindow();
            if (!win) {
                return false;
            }

            const screenFrame = screenFrameFor(win);
            if (!screenFrame) {
                return false;
            }

            const halfWidth = Math.floor(screenFrame.w / 2);
            const halfHeight = Math.floor(screenFrame.h / 2);
            // @ts-expect-error HSWindow has no setFrame() - see proposals/bugfix-hswindow-setframe
            return win.setFrame(screenFrame.x + halfWidth, screenFrame.y + halfHeight, halfWidth, halfHeight);
        }
    };
}
