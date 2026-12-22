# Keynote Capture

A standalone macOS menu bar app for turning the clipboard into a new slide in an open Keynote presentation. It works while you’re in another app, and doesn’t change the clipboard or switch you to Keynote.

## Download

Download the universal `.dmg` from [GitHub Releases](https://github.com/scateu/keynote-capture/releases), then drag **Keynote Capture** into **Applications**. The universal build runs on Apple silicon and Intel Macs with macOS 13 or later. Release builds are signed ad hoc, not Developer ID–signed or notarized, so macOS may block a downloaded copy by default. You can also build it locally using the instructions below.

## Build and run

Requires macOS 13 or later, Keynote for capture, and Apple’s Command Line Tools (or Xcode) for building. No third-party dependencies.

```sh
make
open '.build/Keynote Capture.app'
```

You can copy the built app to Applications and launch it from there instead. It runs from the menu bar (stacked slides with a plus), not the Dock. See [BUILDING.md](BUILDING.md) for setup, installation, and testing instructions.

## Capture an idea

1. Open the destination presentation in Keynote. If more than one presentation is open, bring the intended one to the front in Keynote first.
2. Copy an image, screenshot, text, or a web selection. Press **Control–Option–Command–K**, or choose **Capture Clipboard** from the menu bar icon. If that shortcut is already taken, the menu command still works.
3. The first time, allow **Keynote Capture** to control Keynote when macOS asks. If you declined it, check **System Settings → Privacy & Security → Automation**. No Accessibility or Screen Recording permission is needed.

The helper appends one slide at the end using a blank layout from the presentation’s theme, with no title, body, or media placeholders. It recognizes blank layouts regardless of their language or name. If a custom theme has no blank layout, add an empty layout in Keynote and try again; no slide is added in the meantime.

To type an idea directly, choose **Quick Note…** and press **Command–Return** to append it. A failed capture leaves the draft intact.

- **Images:** An actual clipboard image (including a copied local image file from Finder) takes priority over text. One image is added, centered and scaled to fit without stretching. Copying an image URL alone won’t download it.
- **Plain text and Quick Notes:** Editable Menlo text with **Before Paragraph** set to **0 pt**. Line breaks and blank lines are kept without adding extra space before paragraphs. Long clips get a preview on the slide, and the complete text in presenter notes.
- **HTML:** Web selections become text, with headings, paragraphs, line breaks and lists kept as readable structure. Styling and embedded media are discarded; the helper does not fetch remote content.

Keynote may briefly open a temporary formatting slide for plain-text captures. The temporary file does not contain your clipboard content and is removed after the capture.

## Optional capture timestamp

Choose **Add Capture Timestamp** from the Keynote Capture menu to turn it on or off. It’s off by default and the app remembers your choice. When enabled, new slides get a small, editable local-time label in the bottom-right corner, in `YYYY-MM-DD HH:mm:ss` format. This applies to both clipboard captures and Quick Notes and doesn’t change existing slides.
