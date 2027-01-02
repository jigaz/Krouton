# Burners, copies and the queue

## Destination cards

The right-hand column lists where the disc goes. Each destination is a card. **File › Add Destination Card** (⇧⌘D) adds one; right-click a card for **Run This Card Only**, **Eject Disc** and **Remove Destination Card**.

A burner card has:

- **Speed**, from the speeds the drive offers for the disc in it. The fastest speed isn't always best. On cheap media, or for discs meant for old players, half the rated speed often gives fewer errors. When the drive doesn't offer the chosen speed for the disc in it (a different kind of blank, say), the card shows **Max** and burns at the drive's safe maximum. A **Krouton Server** card has no speed setting: the server's drive burns at its own maximum.
- **Verify**, which reads the disc back after burning and compares it with what was written. Leave it on unless you are short of time.
- **Simulate Burn** (Expert Mode), which runs the whole burn with the laser at reading power. Use it to test a new drive or a new kind of blank without wasting one. Not every drive supports it.
- **Copies**, from 1 to 99.
- **Eject**, and for rewritable discs **Quick Erase** or **Full Erase**. A full erase takes as long as a burn but clears every sector. Both ask you to confirm first, naming the drive and disc, because an erase cannot be stopped once it starts. They act only on the card's own drive, and wait while Krouton burns, erases, rips or prepares a disc, and while that drive is part of a running multi-disc set or being rescued; the same goes for Eject and Erase in the Disc menu and in Settings › Burners & Network. A card whose drive is unplugged offers neither.

Cards that don't burn:

- **Audio Rip**, under **Rip Audio CD**, rips the CD in the drive into the folder shown, one folder per album, as FLAC, Apple Lossless, WAV or AIFF; pick the format on the card, and click **Choose…** to save into another folder. Until you choose one, the folder follows the format (Music › Krouton Rips › FLAC, for example). **Add Output** adds a card for another format, so one rip can make both FLAC and Apple Lossless files.
- **Video Extract**, under **Extract Video Disc**, reminds you that titles are chosen and extracted in the workspace.
- **Label Print Sheet** saves the label as a PNG and a PDF, and **Vector PDF Label** as a PDF only, into the folder shown on the card (Downloads for a new card; **Choose…** picks another), named after the disc title.
- A **Disc Image File** card saves the disc you're burning. Its path must end in a file name: a folder, or a path with no file name, is refused before any work, and the card says what to type. **Choose Folder…** changes the folder and keeps the name. The image moves into place only when it is complete, and it never replaces a file: if the name is already in use, a number is added (Backup 2.iso) and the report says so. To use the name again, move or delete the earlier image first (and its .iso.map, for a copied disc). Under **Duplicate Disc** and **Rescue a Damaged Disc** in Copy, it instead copies the disc in the drive sector by sector into an .iso at the card's path, as Duplicate Disc does, with the rescue engine's map file beside it. **Abort** stops the copy after the current read; run the card again with the same path and the same disc to carry on. Another disc gets a numbered name instead.

## Several burners at once

Each connected burner gets a card under **Active Burners**. When you ask for more copies than there are burners, or burn a set of several discs, the rest wait in the **Waiting Burn Pool** below.

A burner only takes the next disc once a blank is actually in its tray and checked. Until then the disc is only offered to it, and a burner that finishes first takes a disc offered to one that is still empty, so a burner you haven't loaded never holds up the others. The line under the pool's header counts the discs burning, offered, waiting and done.

In a set of several discs, each burner builds only the disc it's given: that disc's files, or for an Audio CD that disc's tracks with its own title, performer and CD-Text, under the disc's volume label. A CD-Extra keeps its data on one disc, so it has to fit one CD.

The pool header switches between:

- **Auto-Assign (Next Free)**: whichever burner is ready first takes the next disc;
- **Ask / Manual**: you choose. Click **Promote** (↑) on a waiting disc to move it to the front, or **Assign ↑** to give it to a particular burner.

Turn on **Auto-Load Next Disc** in Settings › Burners & Network to make a hands-free duplicator: Krouton ejects each finished disc and starts the next as soon as you put a fresh blank in. Between copies the burner's card shows which copy is next ("Copy 3 of 5"), a bar of the copies done, and **Waiting for a blank** until a blank is in.

If another job has the drives when the countdown ends, the copy waits for it and starts when it finishes; the card says so. **Abort** while it waits, or **Cancel Batch**, ends the run. With **Run All**, a later card doesn't take a drive whose copies are still running, so it never burns on the blank meant for the next copy: it waits until the last copy is done (or the run is canceled). A card set to any drive uses another drive instead, a blank one first. Krouton builds a disc image (UDF, HFS or Blu-ray), an audio CD's tracks or an MP3 CD's folder once for all of a card's copies, and builds it again only if the files or the settings it was made from change. It is deleted when the last copy is done or the run is canceled.

Several USB burners on one Mac compete for power and bandwidth. Krouton starts them 10 seconds apart, so their laser calibrations don't all draw power at once, and holds back the next drive while one that is already burning runs short of data.

## Old DVD players and game consoles

Some old DVD players and early game consoles only accept discs that say they are DVD-ROM. Some drives can mark DVD+R discs that way ("bitsetting"), but each maker uses its own unpublished command, and a wrong one can upset the drive's firmware, so Krouton doesn't send any. Use DVD-R discs for those players, or your drive maker's own utility.

## Leaving a disc open

**Disc › Leave Disc Open for More Sessions** burns without closing the disc, so another session can be added later. Depot entries that rely on this, such as a live CD that saves its settings back to its own disc, turn it on for you. Turn it off for discs meant for players or other computers: many can only read a closed disc.

## After the burn

When a burn ends, the burn report shows the drive, the disc, the speed it reached, how long it took and whether verification passed.

A quality grade needs a C1/C2 error scan of the disc, which few drives can do and Krouton can't run yet. So the burn report says the disc was **not measured**, rather than guessing, and **Disc › Copy Archival Quality Certificate** stays unavailable.

## Watching a burn

The bar under the destination queue shows how far the burn has got. **Window › Phase Scope Window** (⌥⌘P), and in Expert Mode the **Scope** button on a burner card, shows a live view of the drive: write speed, the speed the burn asked for ("Target 24x", or "Target Max" for the drive's fastest), buffer fill and progress. **Disc › Reset Phase Scope** clears the first drive's graph and keeps its scope on show; it doesn't test the drive.

While the destination queue or a multi-disc set is burning, Krouton keeps the Mac from going to sleep when it's left alone, so a long Blu-ray burn isn't cut short. The display still turns off after the time set in System Settings › Lock Screen; that doesn't slow the burn, and moving the mouse or pressing a key brings it back. Closing a laptop's lid or choosing Apple menu › Sleep still puts the Mac to sleep, which ruins the disc. Normal sleep comes back as soon as the burn ends, whether it finished, failed or was stopped.

## Stopping

**Disc › Abort Active Operation** (⌘.) stops what Krouton is doing. Stopping during a burn usually leaves the disc unusable. A rewritable disc can be erased and used again. While Krouton is still building the disc image for a burn, or for a Disc Image File card, Abort stops the build at once and deletes the unfinished image. Images saved earlier are never touched. The report says **Burn Aborted** and nothing is written. When a Disc Image File card is saving one image per disc of a set, the images of the discs already finished are kept and listed in the report. The same goes for an MP3 CD's converted folder (ffmpeg) and M-DISC recovery files (par2). Converting an image in the file list (.bin/.cue to .iso and back, or .dmg to .iso and back) and **Mount** in the Disc Image Inspector also hold the drives while they run, so Abort stops them too and deletes the unfinished file.

While the Burn as Multi-Disc Set window is still building the set's images, **Stop** ends that within a few seconds: nothing has been burned yet, and the unfinished images are deleted.
