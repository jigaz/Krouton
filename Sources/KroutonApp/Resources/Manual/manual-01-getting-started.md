# Getting started

Krouton makes CDs, DVDs and Blu-ray discs on a Mac. It burns data discs that open on any computer, Blu-ray and DVD video you've already authored, and disc images you already have. It rips audio CDs, designs disc labels for printing, and can burn on a drive attached to another computer on your network.

## What you need

- A Mac with macOS 14 Sonoma or later, Apple silicon or Intel.
- An optical burner. Apple's own drives and almost any USB burner work. Krouton finds drives through macOS, so a drive that shows up in Finder shows up in Krouton.
- Blank discs that match the drive: CD-R or CD-RW for CDs, DVD±R for DVDs, BD-R for Blu-ray.

If the burner is plugged into a Raspberry Pi, a Linux box, a Windows PC or an older Mac instead, see **Burning on another computer**.

## Burn your first disc

1. Choose what you are making in the **Format Chooser** on the left. For files and folders, pick **Hybrid ISO-9660 + Joliet + UDF**. It opens on macOS, Windows and Linux.
2. Drag files and folders onto the middle of the window, or choose **File › Add Files or Disc Images…** (⇧⌘A).
3. Watch the **capacity bar** at the bottom of the middle column. It shows how full the disc is. If the files don't fit, Krouton plans a set of discs for you.
4. Put a blank disc in the burner. Its card appears on the right under **Active Burners**.
5. Choose **Disc › Run Destination Queue** (⌘B).

Krouton copies your files to a private staging area first, so a file you change or move during the burn can't spoil the disc. When the burn finishes, Krouton reads the disc back to check it if **Verify** is on, then ejects it.

## The window

The main window has three columns.

- **Format Chooser** (left). Every kind of disc Krouton can make, grouped by family: data, audio, video, retro consoles. Hide it with ⌃⌘S.
- **Mastering deck** (middle). What goes on the disc: files, tracks or a disc image, plus the settings for that kind of disc and the capacity bar.
- **Destination queue** (right). Where the result goes. A destination can be a burner on this Mac, a burner on a Krouton Server, a disc image file, an audio rip folder or a label print sheet. Hide it with ⌥⌘S.

The mastering deck keeps room to lay out without wrapping (at least 900 points wide while both side columns show, 600 otherwise). Narrow the window and the side columns shrink first; below about 1,366 points wide there is no longer room for all three, so one side column steps aside (the Format Chooser, unless you last showed it with ⌃⌘S) and comes back when the window is wide enough again. Its toolbar button stays highlighted while it is hidden.

The five workspaces have their own shortcuts: ⌘1 Burn, ⌘2 Disc Image Depot, ⌘3 Copy, Rip & Rescue, ⌘4 Disc Label and ⌘5 Rip Audio CD.

## Switching formats

What you have added follows you to another format of the same kind, and each kind keeps its own list.

- **Audio:** Audio CD, CD-Extra, MP3 CD, DTS-CD and DVD-Audio share one track list: the tracks and their order. Add or remove a track in one and it changes in the others. Titles, artists, gaps, CD-Text, ISRC codes and crossfades belong to the Audio CD editor and stay in it; a format that doesn't use them leaves them as they are.
- **Data:** Hybrid, UDF 2.50, BD-R SL, BD-R DL, BDXL, M-DISC, HFS+, DOS 8.3, Mac OS 9 (HFS), Photo CD and DVD-RAM share one list of files and folders. Settings such as the file system and the PAR2 recovery percentage stay with the format.
- **Video:** DVD-Video, AVCHD, Blu-ray Video and Video CD share one list of video sources. AVCHD's conversion settings stay with AVCHD, and Blu-ray Video keeps its disc size.
- **Burn Image and each game console** keep a list of their own, one image each.

Kinds don't mix by themselves: switch from Audio CD to Hybrid Data and you see the data files, and the track list is waiting when you go back. The disc title, the destination queue (burners and copies) and the label are the same in every format. The disc size, the burn speed and where a set splits into discs are chosen for each format, and Krouton plans the split again for the list it shows.

To put the audio tracks on a data disc as plain files, right-click the file list of a data format and choose **Add Tracks from Audio CD**.

## Expert Mode

Krouton starts with a plain window: what goes on the disc, how long or how big it is, the space left, the burner and the burn button. **Expert Mode** in Settings › General shows the rest: the standards and file systems behind each format, sector, frame and CD-Text pack counts, and the controls most discs never need, such as ISRC and UPC/EAN codes, per-track pauses and the Track Montage Editor, Simulate, the Phase Scope, the sector map and the sector hex viewer. Nothing is switched off when it's hidden: a setting you changed in Expert Mode still applies, and a burner card set to Simulate keeps showing it. While a guided tour runs, the window shows the Expert Mode controls the tour points to. This manual marks the controls that appear only in Expert Mode.

## Projects

Krouton remembers what you were working on and restores it the next time you open it. To keep a disc layout for later, choose **File › Save Project (.krut)…** (⌘S). A project file stores the file list of every kind (the audio tracks, the data files, the video sources and the image), Audio CD edits (titles, performers, pauses, crossfades, UPC, ISRC codes and manual disc breaks), disc breaks and label. It refers to your files where they are; it does not copy them.

## What works today

Krouton is young. These parts are finished and tested on real drives:

- Data discs (hybrid ISO-9660, Joliet and UDF) and discs spanned across several blanks.
- Burning existing disc images (.iso, .cdr, .dmg, .cue/.bin, .toc), including bootable ones, and leaving a disc open for more sessions.
- The Depot: a checked list of downloadable discs, from old live CDs to console homebrew.
- Rescuing a damaged data disc into an image, with a ddrescue-style map so you can retry later.
- Saving a DVD's titles as MKV files (with ffmpeg) or as MPEG files.
- High-definition video on a DVD (AVCHD) that Blu-ray players play, from ordinary video files (with ffmpeg).
- Shrinking a dual-layer DVD onto a single-layer disc (with ffmpeg). Chapters are kept, but a player may pause briefly between them, and multi-angle titles can't be shrunk.
- Already-authored DVD-Video (a VIDEO_TS folder) and Blu-ray video (a BDMV folder, written as UDF 2.50).
- Identifying console disc images (Wii, GameCube, PlayStation, Dreamcast, Saturn, Xbox) and burning them as they are.
- Ripping audio CDs, with MusicBrainz lookup and per-track checksums.
- Audio CDs burned from the Audio CD editor, pauses, crossfades, ISRCs and CD-Text included, or saved as .cue/.bin.
- MP3 CDs converted for the car (with ffmpeg), and M-DISC data discs with PAR2 recovery files (with par2).
- Disc labels exported as 1:1 PDF or 300-DPI PNG.
- Burning on a Krouton Server.
- The `krouton` command-line tool and Shortcuts actions.

These are still being built. Their screens are there so you can see where Krouton is going, but they may not do the whole job yet. Where burning would give the wrong kind of disc, Krouton refuses and says why instead of writing anything:

- Audio CDs on many players and drives. Krouton burns them session-at-once with CD-Text, but this hasn't been tried on many drives yet; burn one and play it before making more.
- DVD-Audio, Video CD and Photo CD discs can't be made yet.
- Authoring DVD or Blu-ray menus from plain video files.
- AVCHD discs on players: the format follows the Blu-ray specification and libbluray reads it, but it hasn't been checked on many players yet.
- Quality grading of a burned disc. Krouton can't run a C1/C2 error scan yet, so the burn report says the disc was not measured and the certificate can't be copied.
- Burning .gdi images (Dreamcast GD-ROM) and compressed images (.wbfs, .rvz, .chd). Krouton names these and explains how to convert them, but can't burn them.

## Getting help

- Choose **Help › Guided Tours** for a tour that highlights the controls on screen. The manual window lists the tours too, each with a line on what it covers.
- Every chapter of this manual is also online at krouton.app/manual.
- **Help › Report a Problem** opens the project's issue tracker on GitHub.
- **Help › Report a Drive** explains how to share what your burner can do, so people with the same model know what to expect.
