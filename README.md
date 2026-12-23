# Keynote Capture

<https://youtu.be/GvxC1cAxnQc>

A standalone macOS menu bar app for turning the clipboard into a new slide in an open Keynote presentation. It never changes your clipboard and leaves you in your current app by default.

<img src="docs/assets/keynote-capture-screen-recording.gif" alt="32-second screen recording showing Quick Note, editable web and Terminal text captures, the menu bar controls, and screenshot capture into Keynote">

## Demo

### Illustrated walkthrough

Pin a deck, add optional timestamps, and see five ways to capture to a blank-layout slide.

<img src="docs/assets/keynote-capture-demo.gif" alt="Illustrated walkthrough of pinning a deck, enabling timestamps, and capturing images, plain text, rich text, Terminal output, and Quick Notes">

### Live: Terminal → Keynote (7.5 s)

Copy styled code with `pbcopy`, then choose **Capture Clipboard as Mono Text**. With **Bring Keynote to Front After Capture** on, Keynote comes forward with the new slide.

<img src="docs/assets/keynote-capture-terminal-demo.gif" alt="Live demo of copying styled Terminal output, using the capture menu, and bringing Keynote forward with a new editable slide">

### Live: Quick Note (6 s)

Type a note and append it as an editable slide.

<img src="docs/assets/keynote-capture-live-demo.gif" alt="Live demo of typing a Quick Note and appending it as an editable Keynote slide">

Shortcuts shown in the recordings may differ from the current defaults. See [Keyboard shortcuts](#keyboard-shortcuts).

## Download

Download the universal `.dmg` from [GitHub Releases](https://github.com/scateu/keynote-capture/releases), then drag **Keynote Capture** into **Applications**. The universal build runs on Apple silicon and Intel Macs with macOS 13 or later. Release builds are signed ad hoc, not Developer ID–signed or notarized, so macOS may block a downloaded copy by default. You can also build it locally using the instructions below.

### If macOS blocks the first launch

Only proceed if you trust the download and have verified the DMG against the release’s SHA-256 checksum. After copying the app to **Applications**, run this in Terminal, then open the app again:

```sh
xattr -dr com.apple.quarantine "/Applications/Keynote Capture.app"
```

This removes quarantine from this copy only. You’ll still need to allow Keynote Capture to control Keynote when macOS asks on the first capture.

## Build and run

Requires macOS 13 or later, Keynote for capture, and Apple’s Command Line Tools (or Xcode) for building. No third-party dependencies.

```sh
make
open '.build/Keynote Capture.app'
```

You can copy the built app to Applications and launch it from there instead. It runs from the menu bar (stacked slides with a plus), not the Dock. See [BUILDING.md](BUILDING.md) for setup, installation, and testing instructions.

## Capture an idea

1. Open the destination presentation in Keynote. By default, captures go to Keynote’s front presentation. To keep using a specific open deck, pick it from **Destination** in the menu bar.
2. Copy an image, screenshot, text, or a web selection. Press **Control–Option–Command–V**, or choose **Capture Clipboard** from the menu bar icon. If that shortcut is already taken, the menu command still works.
3. The first time, allow **Keynote Capture** to control Keynote when macOS asks. If you declined it, check **System Settings → Privacy & Security → Automation**. No Accessibility or Screen Recording permission is needed.

The helper appends one slide at the end using a blank layout from the presentation’s theme, with no title, body, or media placeholders. It recognizes blank layouts regardless of their language or name. If a custom theme has no blank layout, add an empty layout in Keynote and try again; no slide is added in the meantime.

To type an idea directly, press **Control–Option–Command–Space** or choose **Quick Note…**. Press **Command–Return** to close the dialog immediately and append in the background. A top-left notification confirms the slide or reports a failure. If it fails, reopen Quick Note to recover the full draft and its destination.

The Quick Note **Destination** dropdown follows the menu bar by default and refreshes its list of open presentations each time you open it. After a successful append, Quick Note remembers your selection without changing where clipboard captures go. Saved decks are remembered across launches; unsaved decks are remembered for the current session. If a remembered deck is closed, reopen it or choose another destination. Choose **Use Menu Bar Destination** to switch back to the shared default on the next append.

- **Images:** An actual clipboard image (including a copied local image file from Finder) takes priority over text. One image is added, centered and scaled to fit without stretching. Copying an image URL alone won’t download it.
- **Plain text and Quick Notes:** Editable Menlo text with **Before Paragraph** set to **0 pt**. Line breaks and blank lines are kept. Dense captures shrink toward **25 pt** on standard widescreen slides (smaller on small slides). If the text still doesn't fit, the editable box can extend past the slide for you to adjust. No text is shortened or moved into presenter notes.
- **Rich text and HTML:** Keeps text color and bold from RTF and HTML, including bold web headings. The text stays editable in Helvetica at one size per slide, with **0 pt Before Paragraph**. Other source formatting, such as italics, underlines, backgrounds, and font sizes, is dropped. Paragraphs, line breaks, and lists are kept; embedded media is discarded and remote resources aren’t fetched.
- **Terminal.app:** Use Terminal’s regular **Copy** command to include formatting. Terminal captures are editable Menlo text that keeps indentation, syntax colors, and the pane background. Long lines shrink before wrapping, when possible. Inline background highlights aren’t transferred. Terminal is detected when possible; choose **Capture Clipboard as Mono Text** to apply the same formatting to text from any app. A plain-text copy doesn’t contain the original colors.

Keynote may briefly open a temporary formatting slide for text captures. For styled captures, the temporary file contains the formatted slide preview. The file is removed after capture, and the helper never rewrites your clipboard.

## Keyboard shortcuts

Open **Keyboard Shortcuts…** from the menu bar to assign, change, or clear global shortcuts for the app’s menu commands, including **Use Front Presentation** in the **Destination** submenu. Individual presentations are selected from the live menu and don’t have shortcut rows.

| Command | Default shortcut |
| --- | --- |
| Capture Clipboard | **⌃⌥⌘V** |
| Capture Clipboard as Mono Text | **⌃⌥⇧⌘V** |
| Quick Note… | **⌃⌥⌘Space** |
| Append Slide (only inside Quick Note) | **⌘↩** |
| Bring Keynote to Front | **⌃⌥⌘K** |
| Bring Keynote to Front After Capture | None |

Click a shortcut or **Record…**, then press a key with at least two of **Control**, **Option**, **Shift**, and **Command**. Changes save immediately. The dialog rejects duplicate or unavailable shortcuts without replacing the current binding. Your custom bindings take priority over new defaults. Use **Restore Defaults** to reset all menu shortcuts to the defaults above.

## Bring Keynote forward

Choose **Bring Keynote to Front** to switch to Keynote without capturing anything. Enable **Bring Keynote to Front After Capture** to switch to the Keynote app that received the slide after a successful clipboard capture or Quick Note. This option is off by default, is saved across launches, and does not change which presentation receives the capture.

## Pin a destination

Open **Destination** and select any open Keynote presentation. The list refreshes each time you open it, so a presentation opened later becomes available without changing your pin. Clipboard captures and Terminal captures use this destination, and Quick Note follows it unless you choose a different presentation in the dialog. If the pinned presentation closes, capture stops rather than redirecting to a different deck. Choose **Use Front Presentation** to unpin. Menu bar pins last for the current helper session.

## Spelling underlines

Quick Notes don’t check spelling or grammar or autocorrect your text. Editable slides still follow Keynote’s spelling settings, which the helper doesn’t change. To keep editable text without live spelling marks, turn off **Edit → Spelling and Grammar → Check Spelling While Typing** in Keynote.

## Optional capture timestamp

Choose **Add Capture Timestamp** from the Keynote Capture menu to turn it on or off. It’s off by default and the app remembers your choice. When enabled, new slides get a small, editable local-time label in the bottom-right corner, in `YYYY-MM-DD HH:mm:ss` format. This applies to both clipboard captures and Quick Notes and doesn’t change existing slides.

Images and text boxes use nearly the full slide width with a small margin. When timestamps are on, they sit below the content. If very long text still extends into that bottom area, Keynote Capture gives the timestamp a separate column so it doesn’t cover the text.
