# Disc labels

The Label workspace (⌘4) designs printable disc faces at true size: 120 mm for standard discs, 80 mm for mini discs, with the center hole shown so nothing important lands on it.

## Starting from your music or files

Click **Auto Label** to lay out a label from what's on the disc, in one step that **Edit › Undo** takes back:

- **Title**: the disc's title (for an audio CD, its CD-Text) on the top arc. With Apple Intelligence on, a title that looks like a volume or file name, such as SUMMER_2026_FINAL, is turned into a readable one first.
- **Artwork**: the first picture it finds: a staged picture, the artwork embedded in a track, or a cover.jpg, cover.png, folder.jpg, front.jpg or artwork.jpg next to a staged file. It fills the disc as the **Cover Artwork** background, moved off-center when the picture's subject would sit in the hole.
- **Colors**: the label's two colors, taken from the artwork's top and bottom halves. They're what the gradient backgrounds use if you switch to one.
- **Track list**: up to 16 tracks, numbered, with their lengths when Krouton knows them, to the right of the hole.
- **Rim**: the album and artist, upright along the bottom edge.

Over artwork the text is white with a shadow. Without artwork, Auto Label leaves the background and colors as they were. Running it again replaces the title, track list and rim it placed before and leaves your own text layers alone. Afterwards Krouton says what it set.

Everything Auto Label places can be changed afterwards. The artwork is saved in the project.

## Text that follows the disc

- **Edit › Add Curved Text Layer** (⇧⌘L) adds text that runs along an arc of the disc.
- **Edit › Duplicate Selected Text Layer** (⌘D) copies it to the opposite side, turned so it reads upright at the bottom too.
- **Edit › Delete Selected Text Layer** (⌘⌫) removes it.

Set the radius, start angle, size and font in the text inspector. Shapes you draw freehand are tidied into clean vector lines and circles.

## Panorama planets

**Background › Panorama Planet** wraps a panorama photo into the disc with polar coordinates: the bottom of the photo meets in the middle, the horizon becomes a circle, and the sky runs round the rim, like the little-planet photos a 360° camera makes. Click **Choose a Panorama…** in the Planet tool. A 360° panorama twice as wide as it is tall wraps without a seam; for a narrower photo, choose **Blend the ends** or **Mirror** under Seam.

- **Little Planet** curves the ground into a small globe and opens the sky out; **Polar Coordinates** spaces the photo evenly from the middle to the rim, like Photoshop's filter. **Tunnel** turns it inside out, with the sky in the middle.
- **Planet Size** sets how far out the horizon lands; **Rotation** turns the planet and **Twist** swirls it. In Polar Coordinates, **Ground Curve** squeezes the ground towards the middle or spreads it out.
- **Horizon in Photo** says where the photo's horizon is (or drag on the photo); **Crop Sky** and **Crop Ground** leave out the top or bottom.
- **Start at the hub's edge** begins the photo at the edge of the hole, so its stretched middle isn't printed. **Fade at the Rim** and **Fade at the Center** blend into a color you choose, which keeps text readable there.
- **Smoothing** samples each pixel several times; **Starting Points** gives four ready-made settings. Adjust's color, contrast and blur apply to the planet too.

Krouton keeps a link to the photo, not a copy: if you move it, choose it again.

## Lining things up

**View › Show 10mm Alignment Grid** (⌘') overlays a millimeter grid. Zoom with ⌘+ and ⌘−; ⌥⌘0 returns to actual size.

## Printing

The Print tool holds the print settings, and the exports use them:

- **Print On**: a printable disc in an inkjet tray, or US Letter paper. For a disc, **Export PNG** and open the picture in your printer's disc software (Epson Print CD, Canon IJ Label Print) at 100 %. **Export PDF** places the same artwork at 1:1 on a sheet, with the tray offsets.
- **Resolution**: 300 or 600 dpi for Canon and HP, 360 or 720 for Epson.
- **Bleed** carries the artwork 1 mm or so past the rim and into the hub, so a print slightly off center leaves no white edge. Keep text a few millimeters inside the rim.
- **Ink Density** and **Lift Shadows** lighten the artwork for glossy or water-resistant discs, which take less ink than matte ones. They're applied when you export; **Show the density on the canvas** previews the density.

Printers that print directly on discs rarely place the disc exactly where the driver expects. Click **Alignment Test** (or **Save Alignment Test** in the Print tool) and print the sheet on a spare disc: its rings are 1 mm apart, so you can read how far the crosshair is from the disc's center. Enter that as **Offset X** and **Offset Y** (positive X moves the print right, positive Y down), and save it as a preset in the Disc Size tool. A preset for the Epson EcoTank ET-8550 and standard trays is included; add one for each printer you use.

Print on printable discs only: they have a matte white or silver face made to take ink. Let the ink dry before putting the disc in a drive.
