# Keynote Capture

A standalone macOS menu bar app for turning the clipboard into a new slide in an open Keynote presentation. It never changes your clipboard and leaves you in your current app by default.

## Demo

![Illustrated walkthrough showing how to pin a Keynote deck, enable timestamps, and append an image, plain text, rich text, Terminal output, and a Quick Note.](docs/assets/keynote-capture-demo.gif)

The GIF is an illustrated walkthrough, not a screen recording. It shows five ways to append a blank-layout slide to a pinned deck: capture a clipboard image, plain text, rich text from a web page, or Terminal output, or type a Quick Note. All text stays editable, including Terminal output with its syntax colors and pane background. The optional timestamp appears in the bottom-right corner.

### Live demos

- [Terminal → Keynote (7.5 seconds)](docs/assets/keynote-capture-terminal-demo.gif): Start with Keynote hidden, copy a styled snippet in Terminal using `pbcopy`, and choose **Capture Clipboard as Mono Text** from the menu. With **Bring Keynote to Front After Capture** enabled, Keynote comes forward and shows the new slide with editable code.
- [Quick Note (6 seconds)](docs/assets/keynote-capture-live-demo.gif): Type a note and append it as an editable slide in Keynote.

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

To type an idea directly, press **Control–Option–Command–N** or choose **Quick Note…**. Press **Command–Return** to append it. A failed capture leaves the draft intact.

- **Images:** An actual clipboard image (including a copied local image file from Finder) takes priority over text. One image is added, centered and scaled to fit without stretching. Copying an image URL alone won’t download it.
- **Plain text and Quick Notes:** Editable Menlo text with **Before Paragraph** set to **0 pt**. Line breaks and blank lines are kept without adding extra space before paragraphs. Long captures aren’t shortened or moved into presenter notes. The text box may extend past the slide so you can resize it by hand.
- **Rich text and HTML:** Editable Helvetica at one size per slide, with **0 pt Before Paragraph**. Foreground colors from RTF and inline HTML styling are kept. Web headings, paragraphs, line breaks, and lists remain readable; embedded media is discarded and remote resources aren’t fetched.
- **Terminal.app:** Use Terminal’s regular **Copy** command to include formatting. Terminal captures are editable Menlo text that keeps indentation, syntax colors, and the pane background. Inline background highlights aren’t transferred. Terminal is detected when possible; choose **Capture Clipboard as Mono Text** to apply the same formatting to text from any app. A plain-text copy doesn’t contain the original colors.

Keynote may briefly open a temporary formatting slide for text captures. For colored captures, the temporary file contains the formatted slide preview. The file is removed after capture, and the helper never rewrites your clipboard.

## Keyboard shortcuts

Open **Keyboard Shortcuts…** from the menu bar to assign, change, or clear global shortcuts for the app’s menu commands, including **Use Front Presentation** in the **Destination** submenu. Individual presentations are selected from the live menu and don’t have shortcut rows.

Click a shortcut or **Record…**, then press a key with at least two of **Control**, **Option**, **Shift**, and **Command**. Changes save immediately. The dialog rejects duplicate or unavailable shortcuts without replacing the current binding. **Restore Defaults** resets capture to **⌃⌥⌘K**, Quick Note to **⌃⌥⌘N**, and clears the other bindings. **⌘↩** still submits the note from inside the Quick Note window.

## Bring Keynote forward

Choose **Bring Keynote to Front** to switch to Keynote without capturing anything. Enable **Bring Keynote to Front After Capture** to switch to the Keynote app that received the slide after a successful clipboard capture or Quick Note. This option is off by default, is saved across launches, and does not change which presentation receives the capture.

## Pin a destination

Open **Destination** and select any open Keynote presentation. The list refreshes each time you open it, so a presentation opened later becomes available without changing your pin. Clipboard captures, Terminal captures, and Quick Notes all use the same destination. If the pinned presentation closes, capture stops rather than redirecting to a different deck. Choose **Use Front Presentation** to unpin. Pins last for the current helper session.

## Spelling underlines

Quick Notes don’t check spelling or grammar or autocorrect your text. Editable slides still follow Keynote’s spelling settings, which the helper doesn’t change. To keep editable text without live spelling marks, turn off **Edit → Spelling and Grammar → Check Spelling While Typing** in Keynote.

## Optional capture timestamp

Choose **Add Capture Timestamp** from the Keynote Capture menu to turn it on or off. It’s off by default and the app remembers your choice. When enabled, new slides get a small, editable local-time label in the bottom-right corner, in `YYYY-MM-DD HH:mm:ss` format. This applies to both clipboard captures and Quick Notes and doesn’t change existing slides.
