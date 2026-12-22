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

1. Open the destination presentation in Keynote. By default, captures go to Keynote’s front presentation. To keep using a specific open deck, pick it from **Destination** in the menu bar.
2. Copy an image, screenshot, text, or a web selection. Press **Control–Option–Command–K**, or choose **Capture Clipboard** from the menu bar icon. If that shortcut is already taken, the menu command still works.
3. The first time, allow **Keynote Capture** to control Keynote when macOS asks. If you declined it, check **System Settings → Privacy & Security → Automation**. No Accessibility or Screen Recording permission is needed.

The helper appends one slide at the end using a blank layout from the presentation’s theme, with no title, body, or media placeholders. It recognizes blank layouts regardless of their language or name. If a custom theme has no blank layout, add an empty layout in Keynote and try again; no slide is added in the meantime.

To type an idea directly, choose **Quick Note…** and press **Command–Return** to append it. A failed capture leaves the draft intact.

- **Images:** An actual clipboard image (including a copied local image file from Finder) takes priority over text. One image is added, centered and scaled to fit without stretching. Copying an image URL alone won’t download it.
- **Plain text and Quick Notes:** Editable Menlo text with **Before Paragraph** set to **0 pt**. Line breaks and blank lines are kept without adding extra space before paragraphs. Long clips get a preview on the slide.
- **Rich text and HTML:** Editable Helvetica at one size per slide, with **0 pt Before Paragraph**. Foreground colors from RTF and inline HTML styling are kept. Web headings, paragraphs, line breaks, and lists remain readable; embedded media is discarded and remote resources aren’t fetched.
- **Terminal.app:** Use Terminal’s regular **Copy** command to include formatting. Terminal captures use Menlo and keep the indentation, syntax colors, and pane background. Terminal is detected when possible; choose **Capture Clipboard as Terminal Text** to force this treatment. A plain-text copy doesn’t contain the original colors.
- **Inline Terminal highlights:** When the copied text has multiple background colors, **Preserve Inline Terminal Highlights** (on by default) uses a Menlo snapshot. Turn it off to keep those captures editable when you don’t need the inline backgrounds.

Keynote may briefly open a temporary formatting slide for text captures. For colored captures, the temporary file contains the formatted slide preview. The file is removed after capture, and the helper never rewrites your clipboard.

## Pin a destination

Open **Destination** and select any open Keynote presentation. The list refreshes each time you open it, so a presentation opened later becomes available without changing your pin. Clipboard captures, Terminal captures, and Quick Notes all use the same destination. If the pinned presentation closes, capture stops rather than redirecting to a different deck. Choose **Use Front Presentation** to unpin. Pins last for the current helper session.

## Optional full capture in presenter notes

**Full Capture in Presenter Notes** is on by default and remembers your choice. It saves the original text to presenter notes when a capture is shortened to fit or rendered as an image. Turn it off to leave notes empty; long captures still show a shortened preview, with a message that the text was shortened. Captures that already fit as editable slide text don’t add duplicate notes, and changing the setting doesn’t affect existing slides.

## Spelling underlines

Quick Notes don’t check spelling or grammar or autocorrect your text. Editable slides still follow Keynote’s spelling settings, which the helper doesn’t change. To keep editable text without live spelling marks, turn off **Edit → Spelling and Grammar → Check Spelling While Typing** in Keynote.

For a setting that only affects captures, turn on **Paste Text as Image (No Spelling Underlines)** in the helper. It uses the usual Menlo or Helvetica styling and colors, but the slide contains an image rather than editable text. Leave **Full Capture in Presenter Notes** on to keep a copy of the original text. Image mode is off by default.

## Optional capture timestamp

Choose **Add Capture Timestamp** from the Keynote Capture menu to turn it on or off. It’s off by default and the app remembers your choice. When enabled, new slides get a small, editable local-time label in the bottom-right corner, in `YYYY-MM-DD HH:mm:ss` format. This applies to both clipboard captures and Quick Notes and doesn’t change existing slides.
