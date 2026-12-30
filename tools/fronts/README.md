# Measuring a street elevation

Start in the repository root. Keep photos, catalogues, crops, camera corrections
and rendered comparisons under the ignored `.out/`. Only measurements go in
[content/fronts/](../../content/fronts/). Use images whose terms allow
this work. Do not trace lettering, copy pixels into artwork or identify people.

## Make measuring plates

On a Mac with Xcode, fetch the plan with `zsh tools/get-data.sh` or set
`PANAME_PLAN`. The first run builds the tools. Run from the checkout.

The photographs behind the present entries are not part of the project.
Bring your own. Put JPEGs and a file called `photos.json` together under
`.out/mine/` and name that folder with `--store` in every command. Give the camera
position in game metres east and south, the bearing at the centre of the
image in degrees clockwise from north, and the horizontal field of view
in degrees. Use 360 for a full panorama. Give the actual pixel dimensions.
Add the date, credit and licence. Include `eye` in metres if you know it.

```json
[{"file":"street.jpg","at":[671.94,1167.36],"azimuth":139,"fov":360,
  "size":[5760,2880],"eye":1.9,"taken":"2026-03-10T10:15:00",
  "by":["Your name"],"licence":"Your licence"}]
```

```sh
python3 tools/fronts/plates.py --store .out/mine --near 1075 265 40
python3 tools/fronts/plates.py --store .out/mine --names 59502.0 62240.0 --proof
python3 tools/fronts/plates.py --store .out/mine --file .out/list.txt --jobs 2 --audit
```

Look in `.out/plates/`. The text beside each picture gives the pin, the
current entry and the sources. Read metres from the left as you face the
wall. Amber marks show its ends, foot and eaves. Long walls have overlapping
numbered pictures with the same ruler. Short white marks at the top show
where the camera changes. Black means missing pixels.

After editing, repeat with `--proof` and open `.out/proof/`. The bright
lines trace the game's visible painted mesh. Pink marks ironwork. The
plain elevation below uses the same scale and flat colours. The two
panels share the 1568 pixel limit, so use the first plate for fine readings.

Each photo gets one camera correction across all walls. Confidence runs
from 0 to 1 and is a guide. Check corners, adjacent views and the eaves
yourself. A tree, scaffolding, a recessed opening or a bad map height can
still fool the fit. `--audit` compares matching patches in pairs of photos.
Two photos can agree and still be offset from the plan.

Side names are temporary keys in `.out/fronts/runs`. The list file takes
space-separated names, with optional # comments. The command skips current
plates, reports missing pictures and continues. Run it again as files arrive.

## Checking many fronts at once

```sh
python3 tools/fronts/plates.py --store .out/mine --file names.txt --rate rate.txt
python3 tools/fronts/plates.py --store .out/mine --file names.txt --match match.txt
```

Neither writes pictures. `--rate` puts one line per photo in the table: how
well the drawn windows sit on edges in the photograph, and the colours of the
wall in both. `--match` moves all windows of a front together, by up to 2.2 m
sideways, 1.5 m up or down and 8 % in size, until they fit best. The line then
says how many windows found their edges and how far they had to move. A front
that needs a large move, or finds few windows, deserves a look with `--proof`.
Trees, scaffolding and vans give low marks to entries that are right, so a low
mark is a reason to look, never a reason to change the entry.

## Older survey sheets

The four bounds are west, north, east and south in game metres.
Each catalogue is a JSON array next to its images. Each record has `file`,
`at` (east, south), `azimuth` (clockwise degrees from north), `fov` (horizontal
degrees, 360 for an equirectangular image), `size` (width, height in pixels),
and optionally `taken`, `by` and `licence`.

```sh
zsh tools/fronts/sheets.sh plans/sixth-1.plan 600 1140 705 1370 \
    .out/look/photos.json .out/photos/photos.json --views 2 --scale 24
```

Open `.out/fronts/index.html`. Each elevation has a pin, dimensions,
one or more rectified views and the current painted game mesh with a schematic
roof. Click a photograph for the metre ticks. The SVG uses flat approximations
to procedural materials. Compare the ticks, as the browser fits each image to
the page. The preview uses the game's distant mesh, without street objects.

The command builds the CPU checks, applies the same plan repairs as the game,
and exports all street runs plus obstruction rings and boundary polylines to
`.out/fronts/runs`. Only elevations in the box get SVGs. House and run numbers
are **temporary** keys within this export. For a wall or fence use a point
on the corresponding `wall` or `fence` line in `runs`. After editing, refresh
the previews with the second command below. To repeat just the photo step
or run a district coverage estimate, use the others.

```sh
PANAME_PLAN=plans/sixth-1.plan zsh tools/check.sh
.out/check/Settings --fronts plans/sixth-1.plan 600 1140 705 1370
python3 tools/fronts/photos.py .out/look/photos.json --only 59502.0 --views 3
python3 tools/fronts/photos.py .out/photos-all.json --list > .out/coverage
```

The list gives the temporary key, pin, width × eaves height, quality flag
and candidate views with scores. `look72` means record 72, starting at zero,
in the catalogue in `look/`. Seven samples test the viewing angle, frame,
projected pixels per metre and sight lines past other building footprints.
A plus needs at least four clear samples, score 100 and at least one sample
with 60% vertical coverage. The next view favours uncovered parts of the wall.
This estimate cannot see scaffolding, foliage, vehicles or a recessed bay.

The rectifier uses the end-to-end plane, checks the direction against long
horizontal edges, then searches nearby camera locations, yaw and pitch for
contrast at corners, the foot, eaves and ledges. It prints each fitted pose.
A facade with returns, a change of slope, panorama stitching or a wrong
eye height can shift the ruler. Check both ends against adjacent outlines
and compare more than one view. To lock a correction, pass
`--poses .out/poses.json` containing for example
`{"view.jpg":[671.27,1167.75,140,1.9,0]}` in x, z, azimuth, eye height and
degrees up. Use `--out .out/another` to keep the comparison separate.

## Edit one side

Use a UTF-8 `.txt` file in [content/fronts/](../../content/fronts/). Files load
in filename order. Start each side with `front X Z`. Pin the wall within
35 cm of exactly one street run after map repair, away from its ends.
A new pin ends the previous block. A hash starts a comment. Omit unknown
fields. One clause per line, one line per row. Repeat individual objects.

Measure in metres from the **left as you face the wall**, including returns.
X is a centre unless two endpoints are given. Y is a bottom height above
the middle pavement. C is the finished colour in neutral light, six sRGB
hex digits without a hash. Brackets mean optional. A vertical bar separates
choices. Write neither symbol in the file.

### Storeys and windows

* `eaves D` corrects the height of the house: its real cornice stands D
  metres above the one of the plan, `eaves -1.2` below it. All sides of the
  house need the same D. Use it only where both ends of the wall fit the
  plan, because then the scale of the photograph is right.
* `ground H` sets the street storey height. `floors N [H…]` counts storeys
  above it, excluding dormers. Give the height of every storey from the
  first floor up, e.g. `floors 5 3.6 3.4 3.2 3.0 2.7`. They keep their
  proportions and fill the space below the cornice. With one height or none
  all storeys are equal. Their sum must fit to half a storey.
* `row *` sets upper defaults. `row 1`, `row 2` etc. override individual
  fields. `row 0` is independent. Follow each with fields in any order.
* `grid N [pitch]` centres N windows. Or list increasing centres with
  `at 2.1x1.2 5x0.8 8` (width after x overrides `width W`). Or use `empty`.
  `height H` and `sill H` measure the opening and its height above the floor.
* `window normal|studio|ribbon|blind|arcade` chooses ordinary, tall divided,
  wide repeated or filled windows. On row 0 `arcade` opens the wall to a
  covered walk with shops at its back. `blind 2 5` fills just those openings. Number
  windows from 1 on the left, in increasing order, excluding doors and shops.
* `head straight|round|low` shapes the opening. `frame none|flat|moulded|stone [C]`
  surrounds it, in a colour of its own if given. `above none|flat|triangle|arch|key` adds a lintel, pediment,
  curved hood or keystone. `joinery C`, `bars yes|no`, `panes yes|no` control
  paint, security grilles and small panes. `shutters none`, `shutters open C`
  (on the wall, folded as far as the room beside the window asks for), `shutters folding C` (in the reveal) or legacy `shutters C`.
* Upstairs use `balcony none|rail|single` for no guard, a guard inside the
  opening or an individual slab. Append `only 1 3` to select windows for
  rail or single. `balcony running` spans the wall, including bends. Supply
  one or more pairs for shorter stretches, e.g. `balcony running 2 8 11 16`.
  `pattern bars|scrolls|rings|geometric|modern|stone` selects ironwork
  (geometric for the 1930s) or a stone balustrade.
* `bay X width W depth D rows A B [stone|iron]` projects an oriel with its
  own windows on rows A through B inclusive. Keep it on a straight section.
  It replaces axes wholly inside its span. Repeat balconies on the rows
  of a cut corner and place a crown above if visible.

### Masonry

* `wall ashlar|plaster|brick|pale|concrete|curtain [C]` sets the finish.
  Pale means light brick. `base H [C]` adds a stone plinth.
  `courses none|thin|bands` controls automatic trim. `cornice yes|no` and
  `corners yes|no` control the top moulding and corner stones where they fit.
* `grooves [rows A B]` rules the whole wall or rows A through B including
  row 0. `course Y H [C]` adds a projecting band. It stops
  at openings in its way. `panel X0 X1 Y0 Y1 finish C`
  uses any wall finish between those limits, leaving openings clear.
  `pilaster X W Y0 Y1` adds a shallow pier. `column X W Y0 Y1
  [doric|ionic|corinthian] [fluted]` puts a round column before the wall, W
  wide at its foot. Columns of equal height share one beam. `overhang D [C]`
  carries timber eaves D metres out over the street. `parapet stone` puts a
  balustrade on the wall head, any other pattern an iron railing. `pipe X` puts a drain at X. It ends
  above a shop or a door.
* `relief shape at X Y width W` places one carving. Use
  `relief shape along X0 X1 Y width W` for a line of them. A shape is
  `garland|mask|cartouche|console|frieze`. Use the course height Y to
  mount the carving on the band. Balcony slabs already have supports.
* On a separate plan line use `boundary blind H`, `boundary railing H R`
  or `boundary hedge H R`. H measures masonry, R the top section. Only
  `wall` may accompany a boundary.

### Entrances and shops

* `clear` removes all generated ground openings before adding your own.
  Ground axes alone replace ordinary windows. `vents` adds basement lights
  beneath windows with sills at least 1.3 m high.
* `door X W [H] [straight|round|low|arch [C] [carved]] [canopy]`.
  `arch` adds a stone arch, `carved` a frame of cut stone with a cornice where
  there is room, `canopy` a glass shelter. A `gate` takes the same arguments
  except canopy, and `barred` for iron bars before an open passage. Entrances replace overlapping generated
  doors, gates and ordinary windows.
* `shop X W C [awning C] [surround timber|stone] [kind trade] [arch]`.
  Defaults to a timber boutique without awning. An arch implies stone.
  The shop replaces overlapping generated openings. Names are invented.
  Choose a trade from `boutique vacant atelier bakery pastry grocery butcher
  wine cheese icecream fashion shoes jeweller pharmacy perfume optician
  antiques books press gallery tobacco flowers restaurant brasserie cafe
  hotel hair bank`.

### Roof

* `roof mansard|tile|zinc|flat [H]` sets the shared roof and optional rise
  above the eaves (parapet height for flat). A change requires a block for
  every street side. `setback D` moves the last upper storey back D and
  gives it a continuous balcony. Include this floor in the count.
* `dormers none` or `dormers square|round|gable [width W] [count N]`.
  Replace `count N` with `at X X ...` for measured centres. Omit both to
  use the window rhythm where the roof fits.
* `chimney left|right D` measures D along the party wall from that end.
  Listing stacks replaces the house's generated stacks.
  `crown dome|turret|gable|pediment at X width W` caps a selected span.

### Three examples

```text
front 679.32 1256.32
wall plaster d8c5af
floors 2 3.6
ground 3.65
dormers gable width 1.48 count 4
courses thin
row * grid 4 width 1.12 height 1.93 shutters open ece4da joinery e4dfd6 balcony rail only 2 3 pattern bars
row 2 height 1.37 balcony rail pattern bars
clear
row 0 at 1.26 3.72 6.18 width 1.16 height 1.78 sill 0.73 shutters open ece4da joinery e4dfd6
door 8.65 1.23 2.59 straight 88502d
corners no
pipe 4.90
course 6.70 0.13 bca990

front 634.64 1063.10
wall ashlar e5d4b9
floors 4 3.6
ground 4.19
row * at 2.3 5.85 7.4 11.7 width 1.17 shutters folding e5decb balcony rail pattern rings frame moulded joinery e5e1d7
row 1 at 1.8x1.5 4.52x0.86 7.82x1.46 11.7 frame flat
cornice yes
dormers square width 1.47 at 2.30 5.65 8.49
clear
shop 6.58 12.8 203831 kind pharmacy
bay 7.42 width 4.7 depth 0.71 rows 2 4 stone
grooves rows 0 1
course 4.12 0.13 cbb999
course 7.71 0.16 d5be9e

front 705.34 1212.62
wall ashlar e2d2b8
cornice yes
floors 5 3.45
ground 4.2
row * grid 1 width 1.38 height 2.4 frame moulded above key joinery ece4d3 shutters folding e4dacc balcony single pattern rings
row 1 balcony rail
dormers none
row 2 balcony running pattern scrolls
row 5 balcony running pattern scrolls
clear
shop 1.48 2.82 262321 awning 8e2024 kind cafe
grooves rows 0 1
relief mask at 1.48 6.96 width 0.37

```

Run `PANAME_PLAN=plans/sixth-1.plan zsh tools/check.sh`. Check each
pin and compare the refreshed elevation with the photographs. Without a
plan, the checks skip map matching and fitting.
