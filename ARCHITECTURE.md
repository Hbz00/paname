# Inside PANAME

Start with [App.swift](Sources/App.swift), [Game.swift](Sources/Game.swift) and [Renderer.swift](Sources/Renderer.swift). They show how input becomes a change in the world and then a picture. Short file names below refer to Swift files in `Sources/`.

## Building and checking

- [VERSION](VERSION) holds the district version. [build.sh](build.sh) selects the edition, calls
  [tools/compile.sh](tools/compile.sh), joins the Metal programs in filename order, packages resources and signs the app.
  The default is the surveyed town. The small map and Test edition keep their own bundle IDs.
- [tools/data.txt](tools/data.txt) lists GitHub release assets, lengths, SHA-256 digests and licence references.
  [tools/get-data.sh](tools/get-data.sh) verifies local files and stages replacements beside them before renaming.
  Version 0.1.22 fetches five files (about 314 MB). The plan comes from `data-1`, scans and credits from `scans-2`,
  recordings and credits from `sounds-1`. [The data table](README.md#data-and-credits) lists paths and terms.
- [PANAME.xcodeproj/project.pbxproj](PANAME.xcodeproj/project.pbxproj) follows Sources, Shaders and content on disk.
  The shared [PANAME scheme](PANAME.xcodeproj/xcshareddata/xcschemes/PANAME.xcscheme) builds and debugs the script output.
  An aggregate target keeps the single Metal translation unit and resource inventory identical to the shell build.
  The Index target supplies Swift indexing without building a second app on Run.
- [tools/check.sh](tools/check.sh) runs independent checks concurrently. The Swift build also produces the isolated settings runner.
  [tools/plan.sh](tools/plan.sh) links just the plan sources. [tools/sound/main.swift](tools/sound/main.swift)
  runs the mixer checks with isolated preferences. Neither runner constructs a game.
  `PANAME_JOBS=3` runs one group at a time. The checks cover types, format, sound, plan, shops, fronts and settings.
  The front checks use a local survey if available. The audio runner also checks `sounds/sounds.pack` if present.
  [.github/workflows/check.yml](.github/workflows/check.yml) invokes the script on pull requests and manual runs.

## From input to a picture

1. `Main.main` in `App` selects a test, icon generation or the Mac app. Before building a `Game`, the app checks the Mac and the release bundle. The AppKit window stays on the main thread. A worker loads the game. `Press` reports completions from both batches of Metal programs, including the picture kernels. `Cast.start` in `Persona` counts sewing jobs that missed the cache. `Closet` writes to a temporary file and renames it when complete. The app marks a version prepared only when the game is ready. `GameView` feeds keyboard and mouse events to `Input`.
2. A Metal display link calls `AppDelegate.metalDisplayLink`. It reads the controller and calls `Game.tick`. During play, the tick updates the town, player, traffic, people and missions. It then updates the camera, atmosphere, sound and HUD. Menus and the map have their own paths.
3. `Scene` holds the camera and a tree of nodes. `World` groups fixed geometry, repeated models and building details. The renderer walks the nodes and collects the visible parts of the world. Nearby buildings can use modelled windows in place of distant flat fronts.
4. `Renderer.render` prepares the lights and shadows. It draws surfaces, computes lighting with ray-traced bounce light and reflections, then draws glass, particles and rain. The Metal programs live in `Shaders/`.
5. The renderer enlarges the image, applies the camera response and draws the SpriteKit HUD. It presents the result to the window. `Sharpness` uses frame and GPU times to adjust the internal resolution for later frames.

| Files | What to look for |
| --- | --- |
| `Startup`, `Lost` | Hardware and file checks, alerts, progress and graphics errors. `SessionLog` atomically updates a local marker beside the save. A clean quit removes it. On the next launch a leftover marker becomes the Finder report. Only game events and machine details go in the log. |
| `Math`, `Mesh`, `Craft`, `Simpler` | Vector and polygon helpers, mesh construction, shaped parts and simpler geometry for distance. |
| `Materials`, `Textures`, `Scans`, `ScanFormat`, `ScanMend` | The surface table, generated textures, optional packed assets, their file format and texture repairs. |
| `Sky`, `Night`, `Horizon`, `SunLine` | Sky and clouds, lamps, buildings hidden by nearer roofs and potential shadow casters. |
| `Pages`, `Heap`, `Memory`, `Lost` | GPU storage and ray tracing structures, process memory, load measurements and recovery from lost graphics work. `Tracer`, in the same file, builds ray tracing for new pieces in the gap after a picture, since a build beside a picture slows it. |

The arm64 app targets macOS 14 for `CAMetalDisplayLink` and Metal 3.1. It checks for Apple family 7 or later, tier 2 argument
buffers for the texture IDs and geometry addresses, and `supportsRaytracing`. The intersectors run in compute kernels. Apple
family 9 is the threshold for the hardware acceleration notice. `build.sh` records lengths for the plan, scans, strides,
compiled shaders, shop text and studio mask. `StartCheck.missingFile` checks these on launch. The sound pack has its own reader.

`Sharpness` still chooses the adaptive step. `Settings.Quality` multiplies its linear scale by 1, 0.82 or 0.68. This also scales the half-resolution grids for bounce light and reflections. Shadow widths are 2048, 1536 and 1024. Switching replaces both shadow arrays and invalidates their stored views. The sky already spreads cloud updates over 128 frames. Visibility distances, crowds and traffic stay the same.

## Interface

Start with [the look guide](design/LOOK.md). WHOEVER is plain white on ink. PANAME is rose on white behind the roofs.
Menus have white sheets, ink text and a rose selection. Use `L(french, english)` for player text.
Look in [Missions.swift](Sources/Missions.swift) for that function and the speaker names.

| File | Where to make a change |
| --- | --- |
| [HUD](Sources/HUD.swift) | The SpriteKit scene, play display, dialogue, frame counter, small map and base map image. `update` switches between play and menus. |
| [HUDParts](Sources/HUDParts.swift) | `Art` draws symbols. `Shelf` caches strips. `Slip`, `Stamp` and `Trail` put them and routes on screen. |
| [Menus](Sources/Menus.swift) | `Menu.handle` takes keys. `MenuList` lays out the title and pause choices. `leaf` draws controls, credits and discoveries. `menuClick` handles the pointer. |
| [SettingsPage](Sources/SettingsPage.swift) | `Row.text` supplies labels and values. `draw` and `click` share arrow positions and scale. `handle` changes values. `Game.menuInput` passes the remaining actions to the menu. |
| [Settings](Sources/Settings.swift) | Saved preferences, language choice, quality, controls and sound levels. Tests use isolated preferences. `App` handles the native window and controller. |
| [TownMap](Sources/TownMap.swift) | The Paris map, moving, zooming, setting a waypoint, centring and `legend`. A worker draws the detailed sheet as the player moves the map. |
| [MapDrawing](Sources/MapDrawing.swift) | `MapFrame.project` turns metres into points. `MapPin.draw` draws the signs. `MapDrawing.draw` places them and reserves space for labels. |
| [CutPaper](Sources/CutPaper.swift) | `Cut` makes the lettering. `Paper` defines colours, text and contrast. `Strip` lays out a message. `Paper.people` follows `Story.Who` and `Missions.names` in order. |
| [Words](Sources/Words.swift) | Title and film lettering in the scene, plus `Plate` for a chapter. [PaperPass](Sources/PaperPass.swift) and [65_paper.metal](Shaders/65_paper.metal) put the paper and portrait into the picture. |
| [Card](Sources/Card.swift) | A chapter can pause the street for a portrait in ink on rose for 2.5 seconds. After the first 0.35 seconds a fresh press can end it early. |
| [Whoever](Sources/Whoever.swift) | Studio opening, timing and paint mask. `WhoeverView` waits for the street before the dive. `App` starts later showings at `Whoever.home`. [Icon](Sources/Icon.swift) draws the app icon. |

On the Paris map the arrow shows your heading. A story giver has an upright triangle.
The rose route leads to a downward triangle. A white diamond means deliveries, a grey one means the counter is shut.
A smaller rose diamond marks a found view. A square marks the garage and a short bar a closed bridge.
See [the player's key](README.md#your-first-job).

Use `town look` in the Paris build for all interface pictures. To narrow it down, try `town look:menus,map`.
The parts are `play`, `menus`, `map`, `cards`, `names`, `opening` and `cost`.
[LookTest.swift](Sources/LookTest.swift) also checks contrast. `looks` on its own tests a different set of views.

## Two ways to make a city

On the small test map, `City.prepare` in [City.swift](Sources/City.swift) builds the road network. `City.build` visits the
regions between roads. Each can hold water, a block, a park or a monument. The city finishes the shops and adds road markings
and street details. `Street` places details by hand along part of Boulevard Saint-Germain.

| Files | What they make |
| --- | --- |
| `Roads`, `Ground`, `Curbs`, `Landmarks` | The street network, road surfaces and crossings, pavement edges and landmarks. |
| `Row`, `Houses`, `Facades`, `HouseKit` | Individual houses, floors, window bays and reusable building parts. |
| `Dressing`, `Nature`, `Furniture`, `Kerbside`, `Trees`, `Foliage` | Crossing lights, street fixtures, stands, trees and leaves. |
| `Shops`, `Fronts`, `Inside`, `Trades`, `Walls` | Shop locations, fronts, rooms, trade-specific fittings and wall displays. |
| `ShopFloor` | Projects the light bake onto a walking grid. Tests the sill, leaf, furniture and shoulder camera for the player on foot. `Terrace` moves the leaf. Vehicle contact still reads the original street meshes. |
| `Goods`, `Gallery`, `Prints`, `Lettering` | Stock, artwork, printed surfaces and shaped letters. |

[content/shops.txt](content/shops.txt) supplies ordered words for `Trade`, fixed signs for `Shops` and lettering for `Textures`.
[ShopWords](Sources/ShopWords.swift) validates the same file during the build, offline checks and release startup.
Numeric keys match the plan. The existing seeded selection and font calculation still use the ordered words and their UTF-8 bytes.

[Hydrant](Sources/Hydrant.swift) is a worked street mesh. Only the `pieces` scenario in `Street` places it.

### Inside a street shop

`Row` queues bays for `Shops.finish`. The 18 seeded rooms are permanent. Local +z points out, the front is at zero and the room starts 3 cm behind it. `Customers` chooses stands against the baked volume. `ShopFloor` keeps only its columns. Never cut the street block for a door. `Game` restores the four moving fronts after the vehicle geometry has been captured.

`Renderer` finds the room from the lens. `Horizon` and `SunLine` leave its host out of their skylines. Only camera draws use the opening and counter tests. Distant shop paintings end the chunk index list so tracing can stop before them. The frame, room and moving leaf supply the ray geometry. `Prints` and `Terrace` share a two-sided sign. `Inside` marks near opal glass for `30_geometry` with negative u.

`walk shops` checks poses for 20 seconds per room. With pictures it also compares submitted buildings by day and night and times alternating pavement and counter views. Set `SHOP_BASE_SECONDS` and `SHOP_BASE_MB` from a comparable earlier run's ready lines to check startup and memory deltas. Town shops still use painted rooms.

### How the larger town loads

Town mode starts with `--town`, `PANAME_TOWN=1` or a town build. Follow [Town.swift](Sources/Town.swift) and [Loader.swift](Sources/Loader.swift) together.

1. `Town` looks for `PANAME_PLAN` or a bundled `town.plan`. If it can open the plan, `TownMend` repairs it. For development without a plan, `TestTown` makes an invented layout and passes it through the same plan format. A missing or unreadable release plan stops loading with an alert.
2. `PlanFile` defines 256 metre squares. `Flat` works in whole millimetres. `TownGraph` holds the street network and finds routes. Surveyed ground is prepared in `TownLay` so drawing and ground queries can use the same triangles.
3. `Game.tick` passes position and velocity to `Town.step`. `Loader.step` decides what to start and drop. It looks ahead along the direction of travel and accounts for memory. It has no drawing code or worker threads.
4. `Town.make` sends work to a queue. `TownTile` defines the base tile, collision ground and closer pieces for fronts, yards, paint and light. `TownFar` makes a cheaper view. Workers put results in an inbox.
5. `Town.step` drains the inbox. `show` installs pieces that are still wanted. `letGo` removes old ones. The renderer gets an updated list of worlds. Old pieces stay alive for a few more pictures while the GPU may still read them. `arrive` draws nothing until the new place is there, so it lets the old one go first.

Each layer goes as far as it is seen. `reach` is where loading starts, `due` where the piece must be there and `keep` where it goes again, in metres from the nearest point of its square. `keep` lies some 150 m beyond `reach`, because looking ahead asks for pieces up to 120 m early and a car that turns round would otherwise load them twice.

| Layer | What it holds | Seen or used to | Reach, due, keep |
| --- | --- | --- | --- |
| square | Ground, roofs, painted fronts, collision, things that stand about | the skyline | 1250, 600, 1540 |
| fronts | Modelled doors, windows and balconies | 190 m | 300, 210, 450 |
| far | Plain bodies for squares that are not there. Left out below 480 m, where a square always hides it | the skyline | 2600, 1300, 2900 |
| yards | Yard walls and what stands before them | 110 m | 180, 120, 330 |
| paint | Road paint, wear and litter | 240 m | 310, 250, 460 |
| light | Ray tracing structures of a square | 420 m from the ball round it | 540, 480, 690 |

If you draw something farther away, move its three distances too. When all pieces together exceed the limit in `Loader.standard`, every distance shrinks, but none below `due`. `zsh tools/plan.sh loader` drives through a made-up town and checks for late pieces, gaps in the skyline and pieces made twice.

`Pages` gives every part over 256 KB a buffer of its own, which goes back to the system with it. Roofs and yard walls keep one set of corners for the picture and for light (`Geo(over:)`). `M.elsewhere` lists the surfaces that only the small map has. Their pictures are left out in Paris, and `town memory` fails if a shape there needs one.

The two Paris plans both use layout 1. `PlanFile.wholeSixth` selects the larger survey by world name. `Game.earlierLayouts` lists the older saves it accepts. `Game.Save` decodes unversioned records as version 0 and writes version 1. `Game.place` previews the same choice as `Game.load` without moving files. `Welcome` applies defaults to missing progress fields. `TownMend.outlines` checks the ordered rings used by the numbered corners in `Monument`.

On the larger survey, `TownEdge.Outline` indexes the boundary of the first ground triangulation. `TownRim` uses it to continue streets and reject invented buildings on surveyed ground. `TownFloor` closes exposed edges of the finished ground. The tile bounds still size the height grid, map and horizon. `TownSky` selects an overlapping window at the camera so the shader can keep its 2,048 metre repeat.

| Files | Where to follow a change |
| --- | --- |
| `PlanExport`, `tools/paris-import.sh`, `tools/import/` | Export the normal city or convert local survey files into a plan. |
| `TownFloor`, `TownMarks`, `TownPave`, `TownBank`, `TownBridge`, `TownShore` | Ground surfaces, painted bays and signs, pavement wear, river banks, bridges and paths down to the water. |
| `Montparnasse` | Draw the southern skyline from simplified IGN BD TOPO outlines and roof heights. Permanent world chunks keep the tower visible beyond the streamed tiles. The square uses the same collision line as the other closed streets. |
| `TownRim`, `TownEdge`, `TownWall`, `TownPlain` | Fill the edge of surveyed land, bound the town and draw the land beyond it. |
| `PlotHouse`, `FrontPlan`, `TownFront`, `TownSide`, `TownYard`, `Trade` | Turn footprints into roofs and walls. Lay out fronts, back walls, yards and shop types. |
| [fronts](content/fronts/), `FrontSurvey`, `MeasuredFront`, `FrontParts`, `FrontDetails` | After `TownMend`, match observations to the owning street run or boundary by location. Each layout starts with its original seed and applies only that side’s fields. The same openings feed built and painted meshes. HouseKit holds the shared windows, ironwork, bays and carving. Replacement entrances preserve the original numbering slots on the street. |
| [Photo list](PHOTOS-WANTED.md) | Run [tools/photos-wanted.py](tools/photos-wanted.py) from the root with Python 3. It matches uncertain fronts to the nearest number on the street within 22 m. |
| [Survey tools](tools/fronts/README.md), `sheets.sh`, `FrontCheck.swift`, `photos.py`, `Sheet.swift` | CPU validation, SVG elevations, view selection and metre-scaled rectification. The check build alone exposes `--fronts`. All survey imagery stays under `.out/`. |
| `FrontFoot` | Number entrances across the district. Make and place shared ground-floor details on built fronts. |
| `HouseNumbers` | Give each surveyed number from [addresses.txt](content/addresses.txt) to the nearest door, first of all in its own street. |
| `FrontDoors`, `FrontGrand`, `FrontWalk` | Doors of measured houses and the stone round them. Columns, gates and deep eaves of grand buildings. Covered walks behind open arches. |
| `StreetPlates`, `StreetEnamel`, `StreetInk` | Match named junctions to free masonry after entrance numbering. Stream the boards with the fronts. `Materials` uses the gallery slot for a single mipmapped ink mask in the surveyed town. |
| `TownGrand`, `Monument`, `Stonework`, `TownSets`, `TownThings`, `TownSky` | Public buildings, carved details, square decorations, street furniture and sky visibility. |
| [TownGarden](Sources/TownGarden.swift) | Luxembourg planting, terraces, basins, railings and furniture. `town.garden?.seats` gives plan positions, headings in radians and absolute seat heights in metres. |
| [GardenSteps](Sources/GardenSteps.swift) | Luxembourg terrace gaps, landings, sloping banks and stonework. Supplies the same tread heights to the mesh and to walkers. |
| [Palace](Sources/Palace.swift) | Luxembourg palace, Petit Luxembourg and museum. `Monument` owns their shells and roofs. `TownGarden` instances the window bays. |
| [TownRoutes](Sources/TownRoutes.swift) | Builds the surveyed traffic lanes and junction curves once for each direction, lane and vehicle size. Both adjacent turns share the end of a lane. |
| `TownTraffic`, `TownDrive`, `TownWalk`, `TownWay` | Street rules, driving, pedestrian paths and directions to a map marker. |
| `Welcome` | Five contextual hints for a new Paris save. `TownProgress` stores the welcome, discoveries, delivery count, recent addresses and health. |
| `TownRounds` | Builds the directory on a survey worker from fitted shop openings, numbered doors, terraces and pavement connectivity. `Pavements` builds a tree back to a destination on the courier queue. |
| `TownJobs`, `TownCounter` | Dispatch and payment, map routes, counter staff and enamel signs. `TownWay` resumes the player's waypoint after a round. |
| [Story](Sources/Story.swift), [StoryBill](Sources/StoryBill.swift) | The story of the 6th. `Story` knows who offers which `Chapter` where, brings the characters while the player is near, and keeps the saved state. `StoryBill` holds the words and steps of the seven missions. `Missions` plays the steps, on this map and on the old one. |
| `TownParcel` | Parcel models, seat placement and palm contact after the player’s final pose. |
| `TownFinds`, `TownMoney` | Survey viewpoints and the two-second look, delivery and food prompts, café prices and timed garage repairs. |
| `TownSaving` | New game and newer save confirmations, safe autosave intervals, recovery and ordered writes. Each write checks the bytes and decodes a temporary file in the save folder before rotating `save.previous` and atomically replacing `save.json`. Failures set a single warning and shorten the next safe interval to five seconds. |
| [BinPlan](Sources/BinPlan.swift), [BinModel](Sources/BinModel.swift) | Samples the edge between pavement and roadway after shelters, terraces and lamps are known. Measures density on kerbs wide enough to leave the walking line clear. The nearby model shares the yard bin with `TownYard`. |
| `TownSenses` | Tile positions for tree sounds, iron underfoot and pigeon flocks. |
| `TownLamps` | Plain street lamps for streets beyond the end of the city's own lamp list. |
| `TownLife`, `TownStreet` | After a load or Free me, `TownLife` checks the ground, nearby vehicles, obstructions and an open direction. `TownWalk.nearbyPavements` searches the surveyed path segments, excluding garden paths and crossings. These files also handle crowds, café tables, garden chairs and bus shelters. |
| `TownPaths` | Each base tile measures its walking strips and attaches stops to the graph from the built shop fronts and street furniture. |
| `TownRoutine` | Searches the loaded graph for trips, handles the kerb and hands errands to `Life` and tables to `Cafes`. |

`Life.on` selects the original block survey, traffic and shop interiors. A surveyed town uses `Life.district`. Both use `Mind`, `Trip` and the same steering, group, errand, weather and table routines. `Pavement` is the geometry those steering routines need. The block wraps and the town chooses its next edge at a vertex. A walker keeps the current strip and vertex numbers, so the tile can be released during a trip.

### Luxembourg

`Town.furnish` prepares the garden after the survey. The palace record (house 105921, height 2163 in tile 5,3) also lets the material builder recognise this plan before the survey finishes. Positions stay in plan metres until `TownTile` installs each piece in its owner's local coordinates. Fence collision also reaches the neighbouring tile.

`TownGarden.crown` uses the street tree wind and lighting passes. `Foliage` draws the five- and seven-finger chestnut leaves and bakes a layer of them behind the individual twigs. Its smaller mip levels preserve coverage. Crowns follow the local slope while the trunks stay vertical. The same outline and edge shoots carry through the fades. Trees surrounded on all four sides at similar heights share the close mesh and shed the outer side leaves at a distance. Square patches turn with the rounded sides so the leaf groups keep their proportions. The far meshes have 282 triangles for an exposed tree, 106 for an interior tree and 140 for a hedge. `Tree.distant` makes the two farthest levels of every street tree. `TownGarden.finish` brings in the first of them at 218 m instead of 300 m for street trees seen from inside the garden.

`TownGarden.wood` places twigs and leaves at the ends of the chestnut limbs. `25_trees` bakes the plates of bark once on a 1.32 m repeat. The weathering byte carries bark age into `30_geometry` so thinner limbs have smoother skin. Only the garden uses the combination of bark and tint-only material flags.

`GardenSteps` fits each flight to its parapet ends or survey anchors. `TownFloor` splits the bank on every affected tile and builds the stone on the tile containing the head. `TownLay.terrace` gives the height on either side of each nosing. The original water stays in the ground mesh. `TownGarden.wear` adds lawn edges, drains and trapped leaves on the nearby ground. The gravel reuses the sand texture with local wear and puddles in `30_geometry`. The garden side of `Palace` keeps its modelled arches across the basin. `palacePane` in `30_geometry` uses the town rooms up close and filters the glazing bars at a distance. `palaceLight` in `00_common` lights the garden front in both the main picture and traced reflections.

In long views around the garden and on rue de Tournon, `Renderer.joinGarden` packs short visible index ranges of the same mesh and tile after visibility tests. It preserves triangle order and leaves fades and cutouts separate. The log separates the count of static runs before and after packing from the totals for the whole view.

With `PANAME_TOWN=1 PANAME_PLAN=plans/sixth-1.plan`, run `--test <outdir> town garden`. It checks placement, model counts and
standing height across each tread. Views include `garden_near`, `garden_under`, `garden_stairs` and `garden_top`. Pictures are
taken at 11, 17 and 22.5 hours with rain on the last pass. At 11 and 22.5 the test times 40 more frames per view and checks that
the lower quartile of GPU time exceeds the Saint-Sulpice value by at most 2 ms in the same light.

The offline estimate for the full garden is about 22.3 MB. Shared meshes, placement indexes and instance lists account for 8.11 MB, palace shells and roofs 2.00 MB, lawn edges and drains 2.27 MB, stairs and bank triangles 0.26 MB, leaf textures 1.05 MB, chestnut bark 0.70 MB before compression and the distant chestnut 0.03 MB. Three reusable index buffers add up to 7.86 MB on demand. This excludes allocator overhead, temporary working space and acceleration structures.

## Physics and vehicles

The player's movement on foot starts in `Motion`. For vehicles, follow `Game.traffic` in [Drive.swift](Sources/Drive.swift). The chassis advances in steps of 1/120 second. The picture interpolates between steps. `Bump` handles contact with solid shapes. `Crowding` deals with people near vehicles. `Clutter` handles objects that give way.

| Files | Responsibility |
| --- | --- |
| `Vehicles`, `AI`, `Traffic`, `Jam`, `Pursuit` | Vehicle state and models, drivers, lane following, blocked roads and police pursuit. |
| [Bins](Sources/Bins.swift), [BinMotion](Sources/BinMotion.swift) | Streams up to 60 wheeled bins, indexes them for traffic and pedestrian steering, and handles contact and sound. Each chassis step advances thrown bins. A displaced bin keeps its place until both it and its home are distant and out of sight. |
| `Dents`, `DentCache`, `Panels`, `Shaders/29_dents.metal` | Read impacts, keep vehicle damage and debris, refine the nearest panels and cache bent vertices for drawing. |
| `CarBody`, `CarHull`, `CarForm`, `CarCut`, `CarAssembly`, `CarOrder` | Shape a body, cut openings, assemble the parts and order triangles for drawing. |
| `CarCabin`, `CarParts`, `CarDoor`, `Wings`, `CarDriver`, `Headroom` | Interiors, fittings, doors, mirrors, drivers and roof clearance. |
| `Hatch`, `Saloon`, `Sport`, `Police`, `Van`, `Bus`, `BusCab`, `Scooter` | The individual vehicle designs. `Police` builds the patrol car. |
| [FallGround](Sources/FallGround.swift) | Keeps the nearby ground triangles, walls, posts and solid shapes for a falling body. The pose and the simulation query the same surfaces. |
| [FallSkin](Sources/FallSkin.swift) | Samples each fitted scan under outer layers and the finished face, hands and shoes. The fit uses outlines, local sections and a coarse face. The final pass keeps every distinct combination of position, bones and weights. The independent fall check retains all vertices. |
| [FallSurface](Sources/FallSurface.swift) | After `Recovery`, fits the spine and neck to the ground and solves each elbow or knee separately from the hand or foot. The approach, last shoulder roll and body seed choose a leading knee, arm and head turn once per fall. The hips and shoulders settle at different angles. Beside a wall or step, the legs only open where the tread has room. Recovery blends from the displayed joints before the palm takes weight. On uneven ground it checks support around the projected mass. `Actions` times the transfer from a palm and knee to both feet. After planting, the solver checks the facade and compares skin depth and support with the upward travel left for each joint. It records plants from the displayed pose. A new push after rest releases the world-space pose and keeps the lying weights while fitting the next landing. A sideways correction at a riser must also clear the wall. |
| `Riders`, `Cyclists`, `Astride`, `Tumble` | Seated people, two-wheel traffic, the player's riding pose and falls. |

## People and play

`Missions` defines mission steps and the French and English text helper. For a passer-by, start with `Ped` in [AI.swift](Sources/AI.swift) and the decisions in [Life.swift](Sources/Life.swift). For what appears on screen, follow the figure in `Characters` to the pose and the mesh.

| Files | Responsibility |
| --- | --- |
| `Aims`, `Walks`, `Bystanders`, `Fright`, `Weather`, `Birds` | Destinations, pavement routes, street activity, reactions to danger and rain, and pigeons. |
| `Customers`, `Terrace`, `Errands`, `Carry`, `Held` | Shop occupants, café tables, work at the kerb and objects in people's hands. |
| `Crowd`, `Persona`, `Closet` | Cast and appearance, data for drawing a person and the disk cache of finished figures. |
| `Body`, `Skull`, `Mouth`, `Refine`, `Sculpt`, `Throat`, `Complexion`, `HeadMaps` | Body and head geometry, teeth and palate, the neck join and skin textures. |
| `Shaders/34_face.metal` | Brow and lash paint strengths for `35_people.metal`. |
| `Expression`, `Faces` | Facial poses, reaction timing, gaze and animation of the scanned facial bones. |
| `Lids`, `Brows` | Blink weights, wet lid margins, lashes and eyebrow cards on the scanned skin. |
| `Hair`, `Locks`, `Mane` | Hair strips, curls and the outer surface of the hair. |
| `Wardrobe`, `Drape`, `Apron`, `Shoes`, `Folds`, `FoldCloth`, `FoldMaps`, `Swing` | Fit clothes and shoes, compute folds, make surface maps and move loose cloth. |
| `People`, `Strides`, `Gait`, `Motion`, `Footing`, `Contact` | Play recorded movement, blend walks and keep planted shoes in contact with the ground. `Contact` handles light at the sole. |
| `Actions`, `Stance`, `Manner`, `Bearing`, `Upright`, `ArmPace`, `Clear` | Poses, individual posture, balance, arm speed and clearance around clothes. |

## Sound

[Audio.swift](Sources/Audio.swift) runs the audio engine. `Bank` makes short effects in code.
[SoundPack.swift](Sources/SoundPack.swift) reads recordings that replace individual sounds.
Short clips stay in memory. `Streams` reads long recordings, called reels, from disk.
[SoundScene](Sources/SoundScene.swift) places sounds round the listener. [SceneCity](Sources/SceneCity.swift)
chooses a background by place and hour. [ScenePlaces](Sources/ScenePlaces.swift) handles local sources.
`Mixer` and `Volume` in [Synth.swift](Sources/Synth.swift) mix stereo sound and apply the settings.

`Audio.broadcast` calls `compose` for radio stations without a recorded track.
[Music.swift](Sources/Music.swift) handles recorded layers, short cues and radio breaks when available.
[EngineLevels](Sources/EngineLevels.swift) shares gear ratios and load calculations with the offline tests.

[The sound guide](sounds/README.md) covers the recipes, tables and licences.
[tools/soundpack.sh](tools/soundpack.sh) uses `Builder.swift` and `Table.swift` in [tools/soundpack](tools/soundpack).
The game can run without recordings. If the pack is present, `build.sh` also requires `sounds/SOUND-CREDITS.txt`.
Try `PANAME_SOUNDS=off PANAME.app/Contents/MacOS/Paname` or set `PANAME_SOUNDS` to another pack's path.

## Finding a test

`SelfTest` selects a scenario before creating the game. All `--test` checks share one result and print one summary. `finish`
exits with 0 on success, 1 on failure, an early stop or zero checks, and 2 for unknown scenarios. Many files extend that same
type. Start with the scenario name in its switch. The plan runner in `tools/plan/main.swift` calls `PlanTest` separately.

[tools/picture.sh](tools/picture.sh) runs `town picture`. [TownPicture](Sources/TownPicture.swift) resolves a saved view,
district, shop trade or pair of plan coordinates. `TownTest` feeds it through the `town at:` camera and `SelfTest.shot`.
The wrapper requires both a successful exit and a fresh, nonempty JPEG.

| Area | Files |
| --- | --- |
| Settings, Free me input, historical JSON, save failures and recovery, launch checks, marker recovery and exit status | `SettingsTest` (`settings`, no graphics device) |
| Driving, collisions and missions | `DriveTest`, `ContactTest`, `DentTest` (`drive dents`), `BikeTest`, `RiderTest`, `CarTest`, `CarCheck`, `BoardTest`, `TripTest` |
| [FallAudit](Sources/FallAudit.swift) | Compares limb lengths to the rig and joint offsets to the incoming pose. Checks rest motion, reversals, limb and head clearance, bend angles and variation across front and back falls. Tests the loaded knee and hand during the rise and whether two regions support the projected mass at rest. |
| [FallCheck](Sources/FallCheck.swift) | `drive falls` probes the full set of skin points on 200 seeded falls. Checks depth, support, slip, upward speed and CPU time, then reports by part and phase. Captures six views. Use the surveyed town for the bridge ramp. Set `PANAME_FALL_SEED=10000` for a second replay with up to four kerbs and four flights of stairs. |
| [Impacts](tools/laycheck/Impacts.swift) | `zsh tools/laycheck/impacts.sh` needs prepared fall fixtures in `.out/cpu`. They are not part of the project and nothing here makes them, so it stops at once in a fresh copy. With them, fitted scans and the sixth arrondissement plan, it follows a second pedestrian impact through flight and rest, then checks scooter falls where a kerb meets a facade. |
| [Rest](tools/laycheck/Rest.swift) | Needs the same fixtures as Impacts. `PANAME_FALL_SEED=400 LAY_VIEWS=1,7 zsh tools/laycheck/impacts.sh rest` runs a CPU copy of FallCheck with extra skin and joint measurements outside the timed tick. Pass the resulting `.out/lay/400-*.bin` files to `python3 tools/laycheck/views.py` for top and side views. Save each run as `SEED.log` and run `python3 tools/laycheck/report.py LOGDIR [BASELINE]` to pool frame costs, compare poses and check scooter stops. |
| Street life and interactions | `CrowdTest`, `LifeTest`, `LifeCheck`, `JoinTest`, `Mended` |
| [ShoulderCheck](Sources/ShoulderCheck.swift) | Runs in `NeckCheck`. Casts rays in chest space through the skinned backs of fitted coats and jackets at all three detail levels. Counts shirt vertices beyond the outer layer in fall, rise, riding, raised-arm and walking poses. `Wardrobe` tucks the hidden back of the sewn shirt inside the armholes. |
| Bodies, clothes and poses | `PeopleTest`, `FaceCheck`, `CrewLab`, `Fitting`, `NeckCheck`, `HairCheck`, `Opening`, `Sketch`, `Probe`, `Seams`, `Wearers` |
| Walking and turning | `MotionTest`, `MotionStrips`, `StrideTest`, `StepCheck`, `Paces`, `PaceStrips` |
| Interface, map, cards, studio opening, contrast and cost | `LookTest` (`town look` in the Paris build). See [Interface](#interface). |
| Settings pictures in two languages and two sizes, plus quality comparisons | `SettingsTest.settingsLooks` (run `looks` in the Paris build). |
| Entering shops | `ShopTest` (`walk shops` visits the physical rooms, `town shops` checks the loaded picture fronts with `PANAME_TOWN=1`). |
| Ground-floor details, numbering, clearances and build times | `FrontTest` (`town foot`) |
| Covered walks: in through every arch, along the shops and against the piers | `FrontWalkTest` (`town cover`) |
| Walking, errands, café service and riders on either survey | `TownLifeTest` (`town life` photographs dry streets and the same crowd after twenty seconds of rain. Use `town life:0` through `town life:3` for 09:00, 13:00, 18:30 and 22:00 respectively). |
| Street plates, wall contact, lettering cost and map labels at three scales in both languages | `NamesTest` (`town names`, once with each Paris plan) |
| Luxembourg views, placement, tread heights and GPU time | `TownGarden` (`town garden`) |
| Deliveries, discoveries and spending | `JobsTest` (`town jobs` with either Paris plan). Use `worlds` (`TownTest`) for world selection and `town menu` (`TownCheck`) for legacy inventory and title views. On the full Paris plan, `town saves` (`TownHunt`) checks migration, the recovery screen and ten Free me locations. |
| [StoryTest](Sources/StoryTest.swift) | `town story:<chapter>` plays one chapter from the first word to the last, fails it once on purpose and saves it. Add `:second` for the other way out of a choice. `town "places:<street>;<x>,<z>"` lists doors and road points for a new mission. |
| [BinTest](Sources/BinTest.swift) | `town bins` checks the surveyed placement, model counts, vehicle and foot contact, settling on a test street and the cost of 40 resting bins. With `PANAME_PLAN` set, `.out/check/Settings --check-bins` runs the placement and mesh checks on the CPU alone. |
| [TownTurns](Sources/TownTurns.swift) | Builds the street collision index from the survey. `town turns` checks the cached lanes and curves at half-metre intervals without pictures. |
| Town checks and traffic traces | `TownTest`, `TownCheck`, `TownPlay`, `TownHunt`, `TownFaults`, `TownPlaces`, `TownTrace` |
| Image faults and shadows | `GlitchTest`, `GlitchFilm`, `GlitchPlay`, `GlitchSweep`, `GlitchTwins`, `SunCheck` |
| Memory on the road | Needs 8 GB, 16 GB recommended; a fast drive takes about 5 GB. `town trip` in `TownPlay` drives through the whole district in real time. It says when memory rises, the highest reading, what is left once the car has stopped and what a jump back takes. Version 0.1.22 reached 4,886 MB on an M3 Pro. `town churn` jumps between sites. `town memory` in `TownCheck` measures one view. Loading the whole district at once is a separate experiment. See [Reading the memory](#reading-the-memory). |
| Timing, memory and graphics recovery | `Measure`, `FastTest`, `PaceTest`, `MemoryTest`, `ScalerTest`, `LostTest`. `TownHeavy` (`town heavy`) looks for the crossings with most to draw. |
| Filming the game | `TownTrailer` (`town trailer:<file>`) writes pictures and sound of the shots listed in a text file. |
| Audio | `SoundTest` and `SoundLab` (`--sound .out/sound`), `StreetSound` (`--test .out/street street` or `PANAME_SOUNDS=off .out/Small.app/Contents/MacOS/Paname --test .out/radio sound` for the radio on the small map), [offline tests](tools/sound) for mixing, scenes, packs and tables. |

### Reading the memory

Compare two builds by the game's own memory, on the same Mac, one run after the other. The full reading also holds what the graphics driver keeps while pictures are drawn, and that moves by itself.

- Any program that traces rays pays a fixed part, however small it is: 860 MB on an M4 Max. It goes a few seconds after the last picture. No setting of the pipelines changes it.
- The driver also keeps room for the corners in view. That part only grows, so one busy picture raises it for the rest of the run. The chestnuts on Place Dauphine do it on the way from Pont Neuf to Place Saint-Michel. Passers-by and traffic shift it by up to 400 MB between two runs of the same program.
- The town itself stays level on a drive, since `Loader` holds it to its limit.

`footprint -v -p <pid>` lists the blocks from outside. The driver's own are 8 MB and 128 KB each.

### Reading slow pictures

`town drive` gives two figures for a picture: the time by the clock, and the processor's own work. What the clock shows beyond the work is waiting, for the chip, for macOS or for other programs. Close those before measuring, and mind that macOS searches the photo library on the same chip at night. Run two builds in turns, at least twice each: the number of slow pictures changes from run to run.

`SelfTest.drawLikeTheGame` gives a test the priority of the game's drawing thread, and lets SpriteKit ask for the main screen only once. Without it the makers of the town go before the drawing, and a Mac with two screens waits for the window server.

### Scenario exit checks

`SelfTest.run` and `finish` cover every dispatch name. Setup checks do not count towards a scenario.
A successful JPEG write counts as a check for a picture request. A measurement that only prints numbers fails with zero checks.
A batch must not hide an empty selection. Use `tested` around each independently selected task.
Record failures with `check(false, ...)` or `stop` before returning.

These paths needed additional checks beyond the common result handling.

- `settings`, `lab`, `fit`, `scaler`, `differ` and `between` check for empty results, missing inputs, bodies, selections or images.
- `motion`, `paces`, `step`, `pieces`, `corners` and `roads` catch unknown takes, missing sites, empty samples or failed output.
- `heads`, `walk`, `walk shops`, `town shops`, `people`, `strip`, `faces`, `portraits`, `lineup` and `pair` check for missing subjects,
  unknown names or empty batches.
- `scans`, `look`, `own`, `cast` and `street` catch missing models, unknown scenes, failed vehicle entry or no recording location.
- `traffic`, `roadpics`, `streetpics`, `moments`, `terrace`, `joined` and `mended` cover unmatched events, names, sites and batches.
- `drive` (including `contacts`, `bench`, `missions` and `bike`), `bench`, `bike`, `cars`, `chase`, `missions`, `board` and `police`
  catch missing starting positions, vehicles or runs and unknown filters.
- `town` (including `at:`, `jobs`, `faults`, `routes`, `flow`, `walks`, `crash`, `speed` and hunt cases) and `export` check for
  unreadable views, empty routes or sites, missing vehicles, unknown groups and failed export.
- `groups`, `lamps`, `memory`, `sun`, `frozen`, `recover`, `sweep`, `film`, `glitch` and `holes` cover invalid measurements,
  unknown names, missing subjects, empty selections or failed captures.

The standalone plan and sound runners also reject unknown groups and empty runs.
