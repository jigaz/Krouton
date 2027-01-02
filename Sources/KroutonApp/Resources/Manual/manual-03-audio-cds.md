# Audio CDs

## Making an audio CD

1. Choose **Red Book Audio CD (CD-DA)** in the Format Chooser (⌃⌘2).
2. Drag in audio files. WAV, AIFF, FLAC, ALAC, MP3 and AAC all work; Krouton converts each to CD audio (44.1 kHz, 16-bit stereo).
3. Drag tracks to reorder them, or tick some and press ⌥⌘↑ or ⌥⌘↓ (the arrows in the bar above the list) to move them together. The capacity bar counts minutes: 74 on a 650 MB blank, 80 on a 700 MB blank.
4. Fill in the disc's title and artist. These become CD-Text, which many car stereos and CD players show.
5. In Expert Mode, check it with **View › Inspect Compiled Red Book CUE Sheet** (⌃⌘U).
6. Insert a blank CD-R and press **Burn** on a burner card.

Krouton renders the disc exactly as the editor plays it, pauses and crossfades included, and writes it in one pass (session-at-once) with the ISRCs, the UPC/EAN as the disc's catalog number, and CD-Text. Audio discs aren't read back afterwards, because drives can't read audio sectors at an exact position; play the disc to check it. A project longer than one CD is split into discs in the track list; each burner card burns the disc the waiting pool gives it.

A **Disc Image File** card saves the same disc as a .cue sheet and a .bin file instead, to burn later with **Burn Disc Image** or another app. When the project needs several CDs, the one card saves an image of each disc, with that disc's tracks, title, performer and CD-Text: Album_Disc_1.cue and .bin, Album_Disc_2.cue and .bin, and so on, next to the name on the card. The card says how many images it saves; in Expert Mode, **Each Disc's Image** lists their files. A CD-Extra keeps its data on one disc, so it has to fit one CD, and it can't be saved as a .cue/.bin at all. Krouton Server burns data discs and disc images, not audio CDs: save a .cue/.bin, or burn on a drive connected to this Mac.

## Gaps between tracks

Each track has a transition into the next. Tick tracks and choose **Gapless (0s)**, **2s Pause** or **2.5s X-Fade** in the bar above the list; in Expert Mode each track also has its own **Pause** menu and a **Montage** button that opens the crossfade editor below. The transitions are:

- **2 sec Standard Pause**, the normal gap on commercial CDs;
- **1 sec Pause** or a custom pre-gap;
- **Gapless (0s)**, for live albums and DJ mixes that must flow without a break;
- **Crossfade**, where the end of one track fades into the start of the next.

## Shaping a crossfade

Choose **Crossfade** on a transition to open the **Track Montage Editor** (Expert Mode). It shows the outgoing and incoming tracks over a 5-second window; **Zoom Out** widens it to 15 seconds.

Each fade is a curve. Hover near a quarter or three-quarter point of either curve and a faint diamond appears. Click to place a handle there, then drag it to change how that part of the fade rises or falls. Double-click a handle to remove it; **Reset** puts the curves back to the default. The **X-Fade** and **Tension** sliders set the length and overall shape.

Press **Preview** to hear the transition. Changes are audible as you drag.

The editor can float in its own window: **Window › Track Montage Editor** (⇧⌘M). Clicking the small waveform left in the track list brings that window to the front.

The montage header shows the tempo of both tracks and the difference between them, which helps match beat-driven music.

**Match Loudness**, under the crossfade controls, evens out a crossfade between a quiet track and a loud one. It measures the loudness of the end of the outgoing track and the start of the incoming one (ITU-R BS.1770, the method broadcasters use), each over the crossfade plus five seconds of the music next to it, and raises or lowers the incoming track by the difference: "Incoming +2.4 dB to match". The change applies during the crossfade and then eases back over three seconds, so the incoming track settles at its own level without a jump; Preview and the disc sound the same. It is limited to -12 to +6 dB, and a boost stops where the incoming track's own peaks would come close to full scale. If either side is silent there is nothing to measure, and the editor says so. **Measure Again** measures after you change the crossfade's length; click **Match Loudness** again to turn it off. **Edit › Undo** reverts either. A match belongs to the two tracks it measured: when moving, removing or adding tracks gives a crossfade a different incoming track, its match is turned off, and you can measure the new pair.

When the two tracks added together in the crossfade would go over full scale, the editor shows "Overlap clips by +x.x dB". Nothing is turned down for you: **Trim Both** lowers both tracks in the crossfade by that much. Where a fade or a gain changes the level, the burned audio is dithered to 16 bits; the rest of each track is written exactly as decoded.

## CD-Text, ISRC and barcodes

CD-Text holds the disc title and artist and each track's title and artist. The format is old: it only stores Latin-1 characters (ISO-8859-1), at most about 60 characters per field, in no more than 255 small packs for the whole disc. The CD-Text counter warns you before you run out, and characters outside Latin-1 are flagged.

Tracks without tags get their file name as a title. **Tidy Titles** (next to **Write CD-TEXT**) turns those into titles: it drops track numbers ("01 - ", "02. ") and underscores, and when every file name starts with the same artist ("Artist - Song") it moves that into an empty album artist, and a shared album name into an empty album title. Titles you typed and titles from tags are left alone. With Apple Intelligence on (Settings › Labels & Printers), titles written all in lowercase also get capitals, on your Mac; a suggestion that would add, drop or change a word is ignored. **Edit › Undo** puts the old titles back.

**Read Track List from Photo…** (next to **Tidy Titles**) reads the album, its artist and the track titles from a photo or scan of the case, the back cover or the inlay. Add your tracks first (with **Write CD-TEXT** on), then choose the picture, or drop it on the button. The photo is read on your Mac with the system's text recognition; nothing is sent anywhere, and the picture isn't kept. Numbered lines ("1.", "01", "1)"), lengths ("3:42"), lists in two or more columns and "Artist – Title" lines on compilations are understood, and copyright lines, catalog numbers and similar small print are skipped. Titles are matched to your tracks in order, and by length where the photo prints one within 2 seconds of the track's, so an extra or missing track doesn't shift the rest.

Nothing changes until you check the list. The review sheet shows each of your tracks with the title the photo proposes (you can correct it) and a tick box, and the album and artist the same way. Titles you typed yourself start unticked and are replaced only if you tick them; a track artist you typed is never replaced. **Use Titles** applies the ticked rows in one step, and **Edit › Undo** reverts it. With Apple Intelligence on (Settings › Labels & Printers), misread letters in the titles are corrected on your Mac first; a correction that changes more than a few letters, or a different number of titles, is ignored. A sharp photo taken straight on, in even light, reads best.

**ISRC** codes identify recordings (ISO 3901). **Auto-ISRC…** numbers a run of tracks for you from a prefix. **UPC/EAN** is the disc's barcode number, 12 or 13 digits. These three, the CD-Text pack counter and the track lengths in minutes, seconds and frames (MM:SS:FF, 75 frames a second) show in Expert Mode; otherwise lengths are in minutes and seconds, and the editor warns only when the CD-Text is nearly full.

In Expert Mode, check the result with **View › Inspect Compiled Red Book CUE Sheet** (⌃⌘U) or the **.CUE** button above the track list; outside Expert Mode both are unavailable. It shows the track table with every index position and the CD-Text that will be written.

## MP3 CDs for the car

**MP3 / FLAC Car Audio CD** puts your music on a data CD that car stereos can play. Before burning, Krouton converts every audio file (folders are opened in name order) to MP3 at the chosen **Profile**: 320 or 192 kbps constant bit rate, or about 115 kbps variable for the most music per disc (outside Expert Mode these read **Best Quality**, **More Music** and **Most Music**). The files are numbered in play order (**Zero-Pad Prefixes**), listed in PLAYLIST.M3U, and tagged ID3v2.3 with an ID3v1 copy, which older stereos need. **Strip Cover Art & Lyrics**, **Joint Stereo** and the **19 kHz Low-Pass Filter** are encoder settings; the tag version, Joint Stereo and the low-pass filter are shown in Expert Mode. Only the audio goes on the disc, so no .DS_Store or ._ files reach it.

The MP3 CD uses the track list of the Audio CD editor, in its order: tracks you add or remove in either one appear in both. The files are named from the track titles in that list (a track without a title keeps its source file's name), with characters the disc's file systems refuse replaced by an underscore and the name cut to 60 characters. When Krouton converts the files, the title, artist and album from the list are also written into each file's tags; with **Files As They Are** the tags stay as they were.

Converting needs ffmpeg, which you install separately (Homebrew: brew install ffmpeg). Choose **Files As They Are** to burn the files unconverted, still numbered and listed.

**DTS-CD (5.1)** burns DTS-encoded WAV files (44.1 kHz, 16-bit stereo, as DTS-CD files are made) exactly as they are, so a DTS decoder finds the surround stream. Krouton refuses any other file, and crossfades, because converting or mixing would destroy the stream. Pauses and gapless joins are fine.

**Blue Book CD-Extra** (also called Enhanced CD) puts the music in a first session, which every CD player plays, and files in a second session that computers open: videos, lyrics, artwork. Build the tracks as for an audio CD, then add the files under **Data Session** below the track list. Krouton adds the CDPLUS folder the Blue Book expects, burns both sessions in one go, and refuses before writing if the audio, the data and the second session's lead-in and lead-out (about 3 minutes) don't fit. The data session is written in Mode 1, which Macs and PCs read; the Blue Book prefers Mode 2, which only matters to a few old CD-ROM drives. CD-Extra is burned on a drive connected to this Mac; a .cue/.bin image holds only one session, so Krouton won't save one for it.

## Ripping a CD

1. Insert an audio CD and open the Audio CD Ripper (⌘5).
2. Choose **Disc › Scan Audio CD & Look Up Track Names** (⌥⌘R). Krouton reads the track list and fetches album and track names from MusicBrainz. Only the disc's ID is sent.
3. Pick a format: FLAC or ALAC keep every bit in less space; WAV and AIFF are uncompressed.
4. Choose **Disc › Rip Selected Audio CD Tracks** (⇧⌘R).

Tracks are saved in ~/Music/Krouton Rips, in a folder per album, named by the pattern in Settings › Ripping (01 - Artist - Title to start with; a / in the pattern makes folders), and tagged with the album, artist, track and the fields in **CD Info** (⌘I): composer, genre, year, disc number and compilation (Vorbis comments in FLAC, iTunes tags in ALAC, INFO chunks in WAV, text chunks in AIFF). The rip log records each track's CRC-32.

A track gets its name only when all of it was read and saved. If the disc can't be read to the end of a track, the disk fills up, or you stop the rip, Krouton says so, and an earlier rip of that track stays as it was. Ripping a disc again under the same album name uses its folder: each finished track replaces the earlier one, **Album.cue** keeps the tracks you didn't rip again, and the log gets a new entry at the end. Another disc with the same album name, or a second CD without a name, gets a folder of its own (Greatest Hits 2).

When every track of the disc is ripped and **Check With AccurateRip** is on (in Settings › Ripping & Transcoding, or above the track list in Expert Mode), Krouton looks the disc up in the AccurateRip database (only the disc's ID is sent) and compares each track. The track list then shows (in Expert Mode) **AR ✓** with the number of other rips that came out identical, or (always) **AR ✗** when the database has the track but your rip differs, which usually means a scratch. macOS doesn't correct a drive's read offset, so Krouton finds your drive's offset from the database and reports it in the log. Krouton checks AccurateRip v1 checksums; a disc whose only entries are v2 won't match yet. A track with read errors is reported as failed; Krouton doesn't yet re-read damaged sectors to repair it.
