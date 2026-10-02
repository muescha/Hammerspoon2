// Prototype: dark by default (the old site was dark-only); the theme switcher still works.
try {
    if (!localStorage.getItem("tsd-theme")) {
        localStorage.setItem("tsd-theme", "dark");
        document.documentElement.dataset.theme = "dark";
    }
} catch {}
