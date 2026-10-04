# Hammerspoon 2

A modernized rewrite of [Hammerspoon](https://github.com/Hammerspoon/hammerspoon) - a powerful macOS application for automating your Mac using JavaScript.

## WARNING

Hammerspoon 2 is currently considered *EXPERIMENTAL*. There may be crashes, memory leaks, bugs, etc. and the JavaScript API may change radically without warning.

## Minimum requirements

Hammerspoon 2 is targeting to release with macOS 27 as the minium supported version.

Pre-releases up to (and including) 0.0.6 target macOS 15.6 and support both Apple Silicon and Intel

From a future pre-release onwards, builds will require at least macOS 26, and once macOS 27 releases, that will become the minimum target.

## Using Hammerspoon

 * Download one of the pre-releases from GitHub, unzip and place in /Applications
 * Create ~/.config/hammerspoon2/init.js
 * For the JavaScript API docs, see https://cmsj.github.io/Hammerspoon2/ or run hs.docs.show() in the Console window

## Development

### Building

This is an Xcode project. Open `Hammerspoon 2.xcodeproj` in Xcode to build. To generate doc artifacts, run `npm install` in the top level of the repository.

### Editing the JavaScript enhancements

Some modules have a TypeScript enhancement next to them (`Hammerspoon 2/Modules/<mod>/hs.<mod>.ts`). For your editor to know the Swift-bridged `hs.*` API in these files, generate its declarations (`build/generated/dts/swift.d.ts`, not committed):

```bash
npm run types
```

This builds `tools/dtsgen` with Swift and reruns quickly afterwards; an Xcode build generates the same file. Rerun it after changing a module's JS-visible Swift API. The `tsconfig.json` at the top level points editors at these declarations, and `npx tsc` type-checks the enhancements without emitting anything.

## License

See the LICENSE file for details.

## Acknowledgments

This is a modernized rewrite of the original [Hammerspoon](https://github.com/Hammerspoon/hammerspoon) project.
