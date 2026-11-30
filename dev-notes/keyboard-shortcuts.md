# Keyboard shortcuts audit

Written 2026-11-29. Every `.keyboardShortcut(` in `Sources/KroutonApp` (menu bar and views) was
checked against macOS's own shortcuts (Apple's "Mac keyboard shortcuts" page) and the defaults of
common system-wide utilities (Alfred, Raycast, 1Password, Paste, Maccy, Rectangle, Magnet,
CleanShot X, Things, Fantastical). The menu bar's shortcuts are listed in
`Sources/KroutonApp/Resources/Manual/manual-09-keyboard-shortcuts.md`; `Scripts/build-manual.py
--check` fails when one is missing there.

## Rules for a new shortcut

1. Not on Apple's list (⌘G Find Next, ⌘T Show Fonts, ⇧⌘P Page Setup, ⌥⌘M Minimize All, ⌥⌘D Dock,
   ⌥⌘C Copy Style, ⇧⌘V and ⌘B/⌘I/⌘U in the roles Apple gives them, and so on), and not a system-wide
   default: ⌃⌘Q, ⌃⌘D, ⌃⌘F, ⌃⌘Space, ⇧⌘3/4/5/6, ⌘Space, ⌥Space, ⇧⌘Space and ⌥⌘\ are taken.
2. Not a utility default: Rectangle and Magnet use ⌃⌥ with arrows and letters (and ⌃⌥⌘ with arrows),
   Alfred ⌥⌘C (Clipboard History) and ⌥Space/⌘Space, Raycast ⌥Space, Paste ⇧⌘V, Maccy ⇧⌘C,
   1Password ⇧⌘Space and ⌥⌘\.
3. One shortcut, one action. A context menu may show a shortcut only for the same action the menu
   bar gives it; otherwise the menu shows a key that does something else.
4. Rare actions get no shortcut rather than a four-key chord.
5. The label-layer commands (⌘D, ⌘⌫) work only in the Label workspace.

Krouton's scheme: ⌘1 to ⌘5 open a workspace, ⌃⌘1 to ⌃⌘9 choose a format or copy task, ⌃⌘ and a
letter inspects, ⌥⌘ opens a window or toggles a side column, ⇧⌘ adds or reveals.

## What changed

| Action | Was | Now | It conflicted with |
|---|---|---|---|
| Rescue a Damaged Disc | ⌥⌘D | ⌃⌘9 | Show or hide the Dock (system-wide) |
| Extract Video Disc | ⇧⌘V | ⌃⌘8 | Paste's default hotkey ⇧⌘V, and Paste as Plain Text in browsers |
| Duplicate Disc or Shrink a DVD-9 | ⇧⌘K | ⌃⌘7 | Nothing outside Finder (Network); moved so the three copy tasks sit together beside the burn formats |
| Track Montage Editor | ⌥⌘M | ⇧⌘M | Minimize All Windows |
| Show or hide the 10 mm alignment grid | ⌘G | ⌘' | Find Next |
| Add Curved Text Layer | ⌘T | ⇧⌘L | Show Fonts (text editing), New Tab |
| Reset Phase Scope | ⇧⌘P | none | Page Setup |
| Copy Archival Quality Certificate | ⌥⌘C | none | Copy Style; Alfred's Clipboard History. The item is always off until Krouton can measure a disc |
| Copy Disc Summary | ⌥⇧⌘C | none | Copy Style and Alfred's ⌥⌘C chord family, and next to Maccy's ⇧⌘C; a rare action |

Context menus (a shortcut shown for a different action than the menu bar's):

| Where | Item | Was | Now |
|---|---|---|---|
| Destination card | Run This Card Only | ⌘B (runs the whole queue) | none |
| Destination card | Reset Phase Scope | ⇧⌘P | none |
| Depot item | Inspect in Disc Image Depot | ⌘2 (opens the Depot workspace) | none |
| Depot item | Stage Image & Open Sector Hex Inspector | ⌃⌘6 (chooses Burn Disc Image) | none |
| Depot item | Copy Selected Disc or Image Metadata | ⌥⇧⌘C | none |
| Audio CD track | Start / Convert Track | ⇧⌘R (rips the ticked tracks) | none |
| Audio CD track | Locate Source File in Finder | ⇧⌘F (reveals the staged files) | none |
| Staged file | Reveal in Finder | ⇧⌘F (reveals all staged files) | none |
| Label canvas menu | Add Curved Text Layer, alignment grid | ⌘T, ⌘G | ⇧⌘L, ⌘' |

Also: Edit › Duplicate Selected Text Layer (⌘D) and Delete Selected Text Layer (⌘⌫) are now off
outside the Label workspace. A text layer left selected there used to be deleted by ⌘⌫ from any
workspace.

## Checked and kept

- ⌘? Krouton Manual: the standard Help item (macOS's ⇧⌘/ opens the Help menu; an app's own Help item
  takes the key, as Apple's apps do).
- ⌘B Run Destination Queue and ⌘I CD Info & Tags: Bold and Italic only in text styling, which Krouton
  has no shortcut for; ⌘I is Get Info. ⌘E Eject, ⌘. Abort, ⌘R Rescan and ⌘D Duplicate follow Apple's meaning.
- ⌘1 to ⌘5, ⌘0, ⌘+ ⌘− and ⌥⌘0: workspace and zoom keys in Apple's pattern.
- ⌃⌘S (Show or hide the Format Chooser): Apple's sidebar key. ⌥⌘S (Destination Queue) is Finder's
  sidebar key and does nothing elsewhere.
- ⇧⌘A, ⇧⌘D, ⇧⌘F, ⇧⌘O, ⇧⌘R: Finder-window keys (Applications, Desktop, Recents, Documents, AirDrop) that
  Finder does not use inside Krouton. CleanShot X's FAQ mentions ⇧⌘A and ⇧⌘R among capture keys that its
  settings can set; they aren't defaults we could confirm.
- ⌃⌘L, ⌃⌘U, ⌃⌘B, ⌃⌘1 to ⌃⌘9 and ⌥⌘↑ ⌥⌘↓, ⌥⌘P, ⌥⌘R, ⌥⌘⌫: not on Apple's list or any utility's default we found.
