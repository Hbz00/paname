# PANAME and WHOEVER

The game starts with WHOEVER in white on ink. The right eye opens onto the street.
PANAME sits behind the roofs in rose on white, with an ink triangle in the last E.
The app icon takes its P from that same mark.

## Marks and lettering

The contours in `Cut` (Sources/CutPaper.swift) are the final marks.
Keep each signature whole, with a single scale for both axes and solid fills.
`Words` puts the white backing and the game title at the same depth. `PaperPass` compensates
for the camera response at roof edges. Inside the mark the final pass reads the
original sRGB colours directly, keeping the lettering free of film grain.

Use `Cut.word` for headings and numbers. Set sentences and choices in Charter.
Use `L(french, english)` and leave room for accents and the longer translation.
The painted English line is part of the studio animation in both languages.

## Colour

Use `Paper` in `Sources/CutPaper.swift`. Ink is `#101011`, white is `#FFFFFF`,
rose is `#FF9DB0` and fold is `#EC829A`. Reserve red `#C01431` for the hurt border
and the failed mission banner. Keep small text at 4.5 to 1 or better. Add new pairs
to `LookTest.readable`.

## Pages and play

Leave 5% of the width beside the title. Cut the free edge of menu sheets at 6°.
Set ink text on white, with large rose headings and an ink selection on a rose strip.
The map uses ink labels with white edges. The arrow points along the player's heading.
Follow the rose line to the downward triangle.

Keep the street bright. Use small ink strips with white text, tasks at top left,
money at top right and dialogue along the foot. Speed and changes in money take rose.
POLICE stays black on white. Cache strips on `Shelf`.
A chapter holds the street still and pairs the title with a portrait in ink on rose.

## Opening

`Whoever` shares one clock with the sound cues and the loading gate. The first
showing lasts 6.4 seconds. Later showings start on the settled name.
The paint follows the pen travel in `Paint.strokes` (Sources/Whoever.swift). The grayscale
mask in `content/tag.png` stores only the alpha of the original art. Three runs
carry their own beads down the page. If loading takes longer, hold the finished
line just before the dive. Leave the live view visible through the right eye.

Check both languages, day and night, with `town look`.
