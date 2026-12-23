# Building Keynote Capture

## Prerequisites

- macOS 13 or later.
- Apple Command Line Tools, available with `xcode-select --install`, or Xcode. Check your selected toolchain with `xcrun swiftc --version`.
- Keynote is needed to use the app and run the integration test, but not to compile it.

## Build, run, and install

In the project directory:

```sh
make
open '.build/Keynote Capture.app'
```

`make run` does both steps. The Makefile compiles the Swift sources and the Keynote AppleScript, bundles them in `Keynote Capture.app`, and signs it locally. There are no third-party dependencies or Xcode project files to configure.

- For everyday use, quit any running copy of the helper, copy the app from `.build` to Applications, then open that copy. No terminal or background build process is needed once the app has been built.
- Builds target the Mac’s native architecture and use ad-hoc signing by default. They aren’t notarized distribution builds. Use `make clean` before rebuilding with a different `ARCH` or `SIGN_IDENTITY`; it removes only the generated `.build` directory.
- On the first capture, allow **Keynote Capture** to control Keynote. If denied, use **System Settings → Privacy & Security → Automation**. Quit the old copy before opening a rebuilt app so you don’t keep using the previous menu bar process.

## Build the release disk image

```sh
make dmg
```

This builds and verifies a universal app (Apple silicon and Intel), then puts the app and an Applications shortcut in a disk image. The `.dmg` and its SHA-256 checksum are written to `.build/release/`, with filenames based on `CFBundleShortVersionString` in `Resources/Info.plist`. The default build is ad hoc–signed; the target does not notarize the app or disk image.

## Regenerate the README demo

```sh
make demo
```

This renders `docs/assets/keynote-capture-demo.gif` from [the Swift illustrations](scripts/render-demo.swift). It uses macOS frameworks, not a screen recording, and does not launch Keynote or access the clipboard.

## Tests

```sh
make test
make test-keynote
```

Run the tests from a macOS login session so they can access a private test pasteboard. `make test` checks clipboard formats, slide geometry, timestamps, keyboard shortcuts, Quick Note destination persistence and worker error reporting, and that full text and copied images are sent through distinct capture paths. It does not open Keynote or touch the general clipboard.

`make test-keynote` also requires Automation permission for the test runner. It creates disposable Keynote documents, checks slide layouts, order, timestamp clearance, pinning, and that oversized captures retain all text, then exports a test deck to verify saved paragraph spacing, bold, foreground colors, and Terminal backgrounds. The test does not edit any existing document. If your installed Keynote uses the original bundle ID, run `make test-keynote KEYNOTE_ID=com.apple.iWork.Keynote`.
