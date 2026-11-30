# Settings, files and troubleshooting

## Settings

Open Settings with ⌘,. The search field at the top finds a setting by any word in it.

- **General**: appearance, accent colors, **Expert Mode** (see Getting started), and whether Krouton reopens your last project. **Keep these settings in iCloud** shares appearance, units, notifications and their sounds, disc label sizes, which formats the Format Chooser lists, the menu bar choice and Expert Mode with your other Macs signed in to the same iCloud account; language, the label template (it belongs to each project), drives, servers and keys stay on each Mac. If iCloud already holds another Mac's settings, Krouton asks which to keep. Turning it off leaves the settings as they are. **Open and save projects in Krouton's iCloud Drive folder** makes Open Project and Save Project start in the Krouton folder in iCloud Drive (macOS 15 and later), so your other Macs see the same projects; the files a project burns stay where they are, so on another Mac they show as missing unless they're in iCloud Drive too. Builds you make yourself aren't signed for iCloud and say so.
- **Format Chooser**: which disc formats appear in the sidebar. Krouton remembers your choices (and the filter, sort order, column layout and selected rows) the next time it opens; Reset Settings under Storage & Reset puts them back.
- **Disc Image Depot**: where images are kept.
- **Audio & Video**: whether DVD copies and shrinks keep their menus, or play every title in order without them.
- **Ripping & Transcoding**: AccurateRip checking and the pattern ripped files are named by.
- **Burners & Network**: connected drives, Auto-Load and Krouton Servers.
- **Labels & Printers**: disc sizes and printer tray offsets, and whether Auto-Label tidies titles. On macOS 26 or later with Apple Intelligence on, Auto-Label turns a title that looks like a volume or file name (SUMMER_2026_FINAL, 01 track one.flac) into a readable title and subtitle, using only what the disc's names say. It also fills in the artwork search. This runs on your Mac; nothing is sent anywhere. The same switch lets **Tidy Titles** in the Audio CD editor fix the capitalization of track titles, and **Read Track List from Photo…** correct misread letters in the titles it reads.
- **Notifications**: a banner and a sound when a burn or rip starts, finishes or fails, when Auto-Load wants the next blank, and when a Depot download is checked. A finished burn's banner adds what the drive measured, such as "24.0x average · 04:12"; live progress is in the drive's card, the menu bar and the Dock icon, not in banners. Each event has its own sound: one of Krouton's synth voices (Toaster Ding, Burnt Toast, Spindle Trill, Tray Lock and others) or a macOS system sound. The play button tries it, and the sliders button shapes it: pitch, played backwards, lo-fi and metallic. With **Give each drive its own pitch** on, each burner sounds a different interval, so you can tell by ear which one finished or wants a disc. With **Tap the trackpad with each sound** on, a Force Touch trackpad also taps when Krouton plays a sound, a sharp tap for staging and notices and a firmer one when a burn finishes or fails; you feel it only while a finger rests on the trackpad. **Show progress in the menu bar** puts a disc and a percentage in the menu bar while a burn, rescue, AVCHD build or Depot download runs (or always, or never); click it to see each one and to open Krouton. These choices are kept between launches.
- **Accessibility & Language**: higher contrast, spoken progress for VoiceOver, and the app's language. Krouton also follows Reduce Motion in System Settings › Accessibility › Display, which turns off its animations. Translation into nine languages has started with a handful of labels; most of the app and this manual are in English for now. A change of language takes effect the next time Krouton opens; you can also set it in System Settings › General › Language & Region › Applications.
- **Storage & Reset**: shows how much space Krouton's caches, saved session and burn history take, and clears each one. You can also reset Settings to their defaults or the destination queues to one burner card, forget all paired Krouton Servers, give this Mac new server keys (every server then has to be paired again), or do all of these at once with **Reset Krouton**. Each asks first and says what goes and what stays. None of them touches your projects, rips, or images you saved, or what's open now. Caches can't be emptied while a burn, copy or download is running.

## Where Krouton keeps things

- Projects you save: wherever you choose, as .krut files.
- Your session, restored at launch: ~/Library/Application Support/app.krouton/Sessions.
- Temporary staging for burns: in your Caches folder; Krouton removes it after each burn.
- Audio rips: ~/Music/Krouton Rips.
- Keys for Krouton Servers, and the list of servers you paired with: in your login keychain.

## A project or session won't open

Krouton reads projects and sessions in the format it saves today. If a file isn't a Krouton project, was saved in a different format, or is damaged, the banner says it couldn't be opened and nothing in the workspace changes. A saved session that can't be read isn't restored, and Krouton starts with an empty workspace.

## The drive doesn't show up

- Choose **Disc › Rescan Optical Drives** (⌘R).
- Check that the drive appears in **System Information › Disc Burning**. If it doesn't, macOS can't see it either: try another cable or port, and give a USB drive its own power supply if it has one. Many slim USB burners need more power than a hub provides; plug them straight into the Mac.
- Close other apps that use the drive, such as Music or a disc utility.

## The burn failed

- Look at the burn report: it says how far the burn got and what the drive reported.
- Try another blank from a different batch, at a lower speed. Most failures are the disc, not the software.
- Clean the drive's lens with a lens-cleaning disc if it reads other discs badly too.
- A disc that failed midway is usually unusable. A rewritable disc can be erased and reused.

## Krouton stopped in the middle of a burn

If Krouton quits, crashes or loses power while burning from the destination queue, a red banner at the next launch names the drive, the disc, the volume and when the burn started, and says the disc in that drive may be incomplete. A write-once disc that was cut short usually can't be used; erase a rewritable one before using it again. **Dismiss** clears that burn, then shows the next one if there was more than one. Simulated burns aren't recorded. **Clear Burn History** in Settings › Storage & Reset deletes the record.

**Abort** asks the drive to stop a burn right away. While Krouton is building a disc image (with hdiutil or its own UDF and HFS writers), an MP3 CD's folder (ffmpeg) or M-DISC recovery files (par2), or converting or mounting an image, Abort stops the work within a few seconds and deletes the unfinished file. Ripping an audio CD from a queue card stops after the track being read, and the drives stay busy until then.

**Run All seems to wait.** A card whose drive still has Auto-Load copies to burn waits for the last of them, so it doesn't use the blank meant for the next copy. Put in the blank the copy is waiting for, or choose **Cancel Batch** on the card that is copying; **Abort** ends Run All.

## The disc doesn't play or open elsewhere

- For data, use Hybrid ISO-9660 + Joliet + UDF. UDF-only discs and Mac-only formats can't be read everywhere.
- For an old DVD player, try DVD-R instead of DVD+R.
- Car stereos often want MP3 at a constant bit rate with ID3v2.3 tags: use the 320 or 192 kbps profile, or burn a plain audio CD.

## Reporting a problem

Choose **Help › Report a Problem**. Include what you were burning, the drive model, the kind of disc, and the burn report. **Help › Report a Drive** explains how to share what your burner can do; drive reports are collected openly at archive.krouton.app.
