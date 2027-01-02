# Video, copying and other formats

Parts of this chapter describe features that are still being built. Each section says where things stand.

## DVD-Video and Blu-ray

Choose **DVD-Video (VIDEO_TS)** (⌃⌘3) or **Blu-ray Video (BDMV)** (⌃⌘4), pick the Blu-ray size at the top of the deck (BD-R 25 GB, BD-R DL 50 GB, BDXL 100 or 128 GB), and add a disc that is already authored: a VIDEO_TS folder for DVD, a BDMV folder for Blu-ray. For DVD, Krouton writes the VIDEO_TS folder as an ISO 9660 + UDF 1.02 disc with the video files first and in the order players expect, as authored DVDs are laid out; add the folder that holds VIDEO_TS, or VIDEO_TS and AUDIO_TS themselves. Check one disc in your player before making more. For Blu-ray, Krouton writes the BDMV folder as a UDF 2.50 image (what Blu-ray players need) and burns that; add the folder that holds BDMV, or BDMV on its own. Before building the image, Krouton checks that the folder has what players read (index.bdmv, MovieObject.bdmv, playlists, clip information and video) and that the video isn't still encrypted, and says what's missing instead of spending a blank. Hidden files such as .DS_Store, and the AACS and ANY! folders a decrypted copy keeps, are left off the disc. For 4K Ultra HD Blu-ray, choose Blu-ray Video, pick **BDXL 100 GB** or **128 GB**, and burn the authored UHD BDMV folder to a BD-R XL: UHD discs use the same UDF 2.50 file system. Krouton checks that the startup disk has room to build the image (as large as the disc) and that the blank in the drive holds it. Unprotected UHD discs on BD-R XL don't play in every UHD player, so try one disc first. **View › Inspect Video Bitrate Budget** (⌃⌘B) shows whether the video fits the disc at its bitrate.

Authoring menus and chapters from plain video files is not part of Krouton yet, so the workspace has no menu, video-standard or layer-break settings. A Krouton Server writes DVD-Video the same way.

## Copying a disc and fitting DVD-9 onto DVD-5

**Format › Copy, Rip & Rescue › Duplicate Disc or Shrink a DVD-9** (⌃⌘7) copies the disc in the drive sector by sector into an .iso on your Desktop, so a bootable disc stays bootable and a Blu-ray keeps its UDF 2.50. It uses the rescue engine, so a scratch is retried and recorded rather than stopping the copy (see Rescue, below). The image is named after the disc; if that name is already in use on your Desktop, a number is added (MOVIE 2.iso), so copying a second disc with the same name never replaces the first. Audio CDs can't be copied this way; rip them instead. A **Disc Image File** card in the queue makes the same copy, into the folder and name on the card. A folder chosen with **Folder…** is copied file by file. When a dual-layer DVD doesn't fit a single-layer blank, Krouton re-encodes the video with ffmpeg, which you install separately (for example with Homebrew: brew install ffmpeg), and rewrites the disc's navigation files so the menus and chapters still point at the right places. It works out the video bitrate from how long the titles play and how much room the audio and subtitles, which are copied unchanged, take. If the result still doesn't fit a DVD-5, Krouton deletes it, says by how much it was over, and offers **Shrink Again** at a lower bitrate. Each chapter is re-encoded on its own, so a player may pause briefly between chapters, and titles with several camera angles can't be shrunk. Play the image in a player before burning a stack. Krouton doesn't remove copy protection, so it can only copy unprotected discs.

To copy a DVD-Video without its menus, turn off **Keep the DVD menus** next to the shrink option (or in **Settings › Audio & Video**). Krouton then copies the disc's files instead of its sectors, leaves out the menu video, and rewrites the navigation so the disc starts playing as soon as it's inserted and goes through every title in order, then stops. Titles shorter than 5 seconds, which many discs carry as placeholders, are skipped. Pressing Title Menu on the remote starts again from the first title. When the disc is also shrunk, the space the menus took goes to the video. Video, audio tracks and subtitles are copied unchanged. Like the shrink, this hasn't been checked on many players yet, so play the image before burning a stack.

## Extracting video

**Extract Video Disc** (⌃⌘8) saves the titles you tick on a DVD to ~/Movies/Krouton Extracts. Choose:

- **MKV, all audio and subtitles**: each title becomes one .mkv file with every audio and subtitle track, copied without re-encoding. This needs ffmpeg.
- **MPEG file, copied as it is**: each title's pieces are joined into one .mpg file. This works without ffmpeg. If you choose MKV and ffmpeg isn't installed, Krouton falls back to this and tells you.

The titles go in a folder named after the disc. When that folder already has one of them, which happens with the many discs called DVD_VIDEO, they go in a new one (DVD_VIDEO 2), so nothing is replaced. A title is saved only when all of it was read: a title that can't be read to its end gives an error instead of a shortened video, and Krouton goes on with the next one. If you changed the disc after the scan, its titles are shown first. Stop removes the title it was working on.

Unprotected discs only: Krouton doesn't remove copy protection.

## Rescue

**Format › Copy, Rip & Rescue › Rescue a Damaged Disc** (⌃⌘9) copies a damaged CD-ROM, DVD or Blu-ray data disc into an .iso. Krouton copies everything that reads easily first, skipping ahead past trouble, then goes back to the damaged areas one sector at a time. Sectors that never read are saved as zeros.

Beside the image, Krouton keeps a map file (name.iso.map) in GNU ddrescue's format, saved every few seconds. The bar under the controls shows the disc as it goes: what's copied, what's still to try and what's bad. To try again, clean the disc or move it to another drive and start a rescue with the same name in the same folder: Krouton reads only the sectors still missing. It first compares the disc with the unfinished image, and carries on only if they match. Another disc, a disc that can't be compared, or a name whose image is already finished gets a new image with a number (Rescued Disc 2.iso). Raising **Retry each bad sector** spends longer on stubborn sectors. You can also hand the image and map to ddrescue itself.

Krouton unmounts the disc while it works so it has the drive to itself. For a scratched audio CD, use **Rip Audio CD** instead.

## AVCHD

**AVCHD High-Definition** puts high-definition video on an ordinary DVD blank, laid out like a Blu-ray disc. Most Blu-ray players and the PlayStation 3, 4 and 5 play it; DVD players don't.

Drop video files (MP4, MOV, MKV and most others) on the deck, choose **DVD, 4.7 GB** or **Dual-layer DVD, 8.5 GB**, and click **Make Disc Image**. This needs ffmpeg (for example: brew install ffmpeg). Krouton converts each file to Blu-ray video (1080p, 1080i or 720p H.264, whichever is closest to the first file's frame rate) with Dolby Digital sound, at up to 18 Mbit/s, or lower so everything fits. About 30 minutes fit a single-layer DVD at full quality, and up to about two hours at lower rates; Krouton refuses more than the disc can hold at a watchable rate.

The files play one after another as a single title, with a chapter at the start of each and every five minutes. There's no menu. The finished image is saved in Movies › Krouton, named after the disc's title, and opens in **Burn Disc Image**: put in a blank and burn. If an image of that name is already there, it's kept and the new one gets a number (HD Video 2.iso). Each can take up to 8.5 GB, so delete the ones you no longer need. Converting takes about as long as the video plays, often longer. On a Mac that encodes H.264 in hardware (every Mac with Apple silicon, and most Intel Macs), 720p video that fits at the full 18 Mbit/s is converted in hardware, which is much quicker. 1080p and 1080i always use the software encoder, which writes the picture structure Blu-ray asks for at 1080 lines; discs filled at lower rates use it too, because it keeps more detail per bit. If the hardware encoder can't be used, Krouton converts in software instead.

Players differ, and this hasn't been tried on many yet: burn one disc and check it before making more.

## Retro consoles and old computers

The **Format › Game Console Discs** menu lists formats for the Wii, GameCube, PlayStation 1 and 2 and the original Xbox; Krouton also recognizes Dreamcast and Saturn images. Drop an image you own on the deck and Krouton reads its header to tell you which console and game it is, its region, which blank to use, and what that console needs to play a burned disc. It then burns the image exactly as it is.

Consoles were built to refuse burned discs. Most need a modchip, a soft-mod or a loader such as Swiss (GameCube) or USB Loader GX (Wii), and several of those are in the Depot's **Console Homebrew** channel. Wii and GameCube discs are best played from a USB drive or SD card with those tools rather than burned. Some older consoles only read DVD-R; Krouton doesn't set the DVD-ROM book type on DVD+R (see Burners). Only make copies of games you own.

**Dreamcast.** A self-booting Dreamcast .cdi (DiscJuggler) image holds two sessions, audio then data, and Krouton burns it as those two sessions, reading the tracks straight from the image. The game boots only if its data lands at the sector it was built for, so Krouton works out where the burn will put it and refuses the image, before writing anything, when that doesn't match. Images laid out another way (data then data, for example) are refused too. Use a CD-R, not a CD-RW, at a low speed; Dreamcasts made before late 2000 boot such discs without a modchip. A .gdi is a GD-ROM dump, a 1 GB format no burner can write, and is refused. Dreamcast burning hasn't been tried on real hardware yet, so test with one blank first.

Settings › Format Chooser also lists formats for old computers: Mac OS 9 discs with classic HFS and strict 8.3 names for DOS and Windows 95. Mac OS 9 discs are written as classic HFS and DOS 8.3 discs as ISO 9660 Level 1 (see Data discs).
