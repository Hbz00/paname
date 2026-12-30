# PANAME

**A game by WHOEVER · Version 0.1.22** · [Download the Mac app](https://github.com/Paul-HenriBJT/paname/releases/latest) (about 260 MB)

![PANAME, the title screen above the roofs of Paris](pictures/title.jpg)

PANAME is an early open-world game set in the real 6th arrondissement of Paris.
WHOEVER is a public game studio. Whoever turns up can help make the game. **You work here now.**

**You can add whole districts, vehicles, quests, sounds, music, photos, translations and ports to other systems.**

1. [Build the rest of Paris](https://github.com/Paul-HenriBJT/paname/issues/1)
2. [Photograph buildings in the 6th](https://github.com/Paul-HenriBJT/paname/issues/2)
3. [Improve character models and animation](https://github.com/Paul-HenriBJT/paname/issues/3)
4. [Record sound effects for PANAME](https://github.com/Paul-HenriBJT/paname/issues/4)
5. [Fix the traffic](https://github.com/Paul-HenriBJT/paname/issues/5)
6. [Add bicycles](https://github.com/Paul-HenriBJT/paname/issues/6)
7. [Add more vehicles](https://github.com/Paul-HenriBJT/paname/issues/7)
8. [Put boats on the Seine](https://github.com/Paul-HenriBJT/paname/issues/8)
9. [Build places we can walk into](https://github.com/Paul-HenriBJT/paname/issues/9)
10. [Join the story team](https://github.com/Paul-HenriBJT/paname/issues/10)
11. [Bring PANAME to more platforms](https://github.com/Paul-HenriBJT/paname/issues/11)

Open your number and say which piece you'd like. [See what each team needs](HELP-WANTED.md), [pick a first task](FIRST-TASKS.md)
or [write a mission](MAKE-A-STORY.md). You can help without programming.

**There can be many PANAMEs.** Add to this one, or build and share your own version with your own stories and streets.
They can grow side by side, and the best ideas can travel from one to another.

**Unsure where to start?** Give Claude or Codex this project link and ask “How can I help?” It will find [the guide for AI helpers](AGENTS.md).

**Public code, free for non-commercial use** under [PolyForm Noncommercial 1.0.0](LICENSE.md).
Not connected with Rockstar Games or Take-Two.

## Play in Paris

Walk through the Luxembourg Gardens, drive, make deliveries or look for 24 hidden views.
In seven missions, Zélie tries to save her uncle's bistro. The story includes a night race and has two endings.
Expect fights, guns and police chases. You can play in French or English.

To play, use an Apple silicon Mac with macOS 14 or later and Metal ray tracing.
Needs 8 GB, 16 GB recommended; a fast drive takes about 5 GB.
See [first start and settings](#first-start-and-settings) for the downloaded app.
You can also [build it yourself](#build-and-play).

![The roofs of the 6th in the evening](pictures/roofs.jpg)

| | |
| --- | --- |
| ![A street in the rain](pictures/rain.jpg) | ![A night ride along the Luxembourg Gardens with the police on her heels](pictures/night-ride.jpg) |
| ![Crossing the Pont Neuf](pictures/pont-neuf.jpg) | ![Gustave gives the first mission](pictures/gustave.jpg) |

## How it was made, and what is weak

It started with a single prompt. Over the holidays Claude Opus 5.6 in ultracode wrote most of the code on one MacBook Pro.
Codex (GPT-6.3 Astra) wrote parts of it. Paul-HenriBJT steered the work with short messages.
Codex also made the launch film from scenes of the game, with a generated voice and generated music.

Kerbs, crossings, trees, lamps and the outline and height of the buildings come from open data
of the City of Paris, Apur and IGN. [An import tool](tools/paris-import.sh) joins them into one file of 4.5 MB.
The game uses that file to build the streets around the player. We used street photos to describe 5,426 house fronts
in [plain text](content/fronts). You can correct a window in a text editor.

The game mixes real recordings with sounds made in code. Listen to the gravel in the garden
or try the three radio stations in a car. The [credits](#data-and-credits) cover recordings, people,
motion, a sports car, surfaces and survey data.

**What still goes wrong**

* Drivers can get stuck, especially in the race. Some falls and collisions shake.
* Faces look artificial close up. The story has written dialogue and no spoken lines.
* Screams, laughs, car crashes, radio jingles and the studio opening [still need a real sound](https://github.com/Paul-HenriBJT/paname/issues/4).
* You can see into shops in the district, but you can't go inside. Only the small test map has walk-in shops.
* Trees and parked vans hid parts of the fronts. We guessed some windows, roofs and courtyards.
* Testing so far has been on an M3 Pro and a MacBook Air M5. We need speed reports from other Macs.

See [where help is wanted](HELP-WANTED.md) for ways to improve these parts or port the game.

## Build and play

Install Xcode 16 or later with the Metal compiler. Open it once. You also need Python 3, which Xcode brings along.
From Xcode 26 on, run `xcodebuild -downloadComponent MetalToolchain` to get the compiler.
Run these commands in Terminal from the project folder. For a fork or source ZIP, replace the first command
with `zsh tools/get-data.sh Paul-HenriBJT/paname`.

```sh
zsh tools/get-data.sh
zsh build.sh
open PANAME.app
```

To help, look at the [help list](HELP-WANTED.md), [pick a first task](FIRST-TASKS.md) or open an issue to report a fault.
You can help without writing code. Read [how to contribute](CONTRIBUTING.md).

### What the commands do

The build uses the whole Mac for a few minutes. `PANAME_JOBS=3 zsh build.sh` takes longer but leaves room for other work.

On a fresh copy, `tools/get-data.sh` downloads five files totalling about 314 MB. It uses the GitHub repository named by `origin`.
You can supply the repository name as an argument or set `PANAME_REPO`.
For public files the script tries curl first. For private files, sign in with `gh auth login` and run
`PANAME_GH=1 zsh tools/get-data.sh`. Run the same command again after an interruption.
It keeps verified files and restarts missing or damaged ones.

PANAME uses Swift and Metal. The default build includes the surveyed district, scanned models, recorded movement and the sound pack if present.
It writes `PANAME.app` in this folder, replacing a previous PANAME build there.
It draws the icon and signs the app locally. See [saved games](#saved-games-and-getting-unstuck) before changing maps.

### Your first job

Choose **Play**. Gustave calls a few seconds into a new game. Open the map with **M**.
Drag to move it, scroll or use **+** and **−** to zoom, and press **C** to centre it on you.
Click to set a waypoint. Press **M** to return to the street.

| On the map | What it means |
| --- | --- |
| Ink arrow | You and the way you're facing |
| Upright triangle | Someone offering a story mission |
| Downward rose triangle | Your destination. Follow the rose line. |
| White diamond | Open delivery counter |
| Grey diamond | Closed delivery counter |
| White square | Garage |
| Small rose diamond | A view you've already found |
| Short horizontal bar | Closed bridge |

Find Gustave outside the Zinc Doré on Rue Saint-André-des-Arts. Walk up and press **E**.
Press **J** within 45 seconds of a failed mission to return to the giver and try again.
Between missions, look for a **COURSES** sign and press **E** at the counter.
Hot meals go out day and night. Other delivery counters open from 7 am to 11 pm.

For a first change, edit the words after `9 |` in [content/shops.txt](content/shops.txt).
Rebuild with `zsh build.sh`. Run `tools/picture.sh shop-9 14 clear` to get a JPEG path.
Run `zsh tools/check.sh` and send the change with before and after pictures.
[Contributing](CONTRIBUTING.md) walks through the example.

### Xcode and other builds

After fetching data, open `PANAME.xcodeproj`. Select **PANAME** and press Run.
The scheme builds the same app in `.out/xcode/` with debug symbols. Optimisation can affect stepping.
The **Index** target gives Xcode the Swift sources for navigation. It has no app resources.
The folders follow changes on disk.

To work without the downloads, build the small map.

```sh
EDITION=small zsh build.sh .out/Small.app
open .out/Small.app
```

Quit the app before trying another map. The small map has its own save.
The command below uses the small build to make an invented town. It shares the Paris save path,
so back up your Paris save first.

```sh
.out/Small.app/Contents/MacOS/Paname --town
```

The Test edition uses the small map and has its own preferences and save.

```sh
EDITION=test zsh build.sh .out/Test.app
```

[VERSION](VERSION) sets the release version. `TRIAL` replaces its last number.
This example names the plan, sets a build folder and writes the app to a different place.

```sh
EDITION=town TRIAL=21 PLAN=plans/sixth-1.plan PANAME_BUILD=.out/build zsh build.sh .out/Paris.app
```

## First start and settings

Unzip the download and drag **PANAME** to Applications. The app is signed locally.
If macOS cannot verify it, click **Done**. For a copy you trust from the project release,
open **System Settings > Privacy & Security**, find PANAME and click **Open Anyway**.

The first start of a version can take 35–90 seconds. Later starts usually take about five seconds.
The loading bar tracks work on the graphics and people. The studio name appears in white on ink.
PANAME appears in rose on white behind the roofs. Menus use white sheets with a rose strip on the selected row.
You can skip the studio opening with a key, a click or a controller button, or switch it off in Settings.
If you quit during preparation, some work may run again next time.

Click **Settings** on the title or pause screen, press **S** or press **X** on a controller.
Move with the arrows, directional pad or left stick. Use left and right to change a value.
Return or A advances a value or activates the selected action. Escape or B goes back.
Click a setting to select the row, then click its arrows to adjust it. **Restore defaults** resets all choices immediately.
The game saves choices in this edition’s Mac preferences.

* On an 8 GB Mac or a chip without hardware ray acceleration, automatic quality starts at Balanced.
  Otherwise it starts at Full. The game adjusts sharpness first, then changes level if needed.
  You can choose Full, Balanced or Fast yourself. You can also turn on full screen and a frame counter.
* Adjust master volume, background sounds, vehicles, voices and footsteps, music and radio, and game signals.
* Change mouse and controller speeds, reverse vertical look or turn off camera shake.
* The game uses French if it is first in your Mac language list. Otherwise it uses English.
  Pick either language in Settings or press **L** on the title or pause screen.

After an unexpected stop, choose **Show report** on the next title screen, press **R**
or use the controller's **Y** button. Finder shows `Paname-report.txt` beside your save.
It lists the game and macOS versions, chip, memory, last loading step and up to 200 game log lines.
The game sends nothing.

## Saved games and getting unstuck

Paris uses `~/Library/Application Support/Paname Town/save.json`.
The game saves about once a minute when safe, after deliveries, purchases and discoveries, and on quit.
`save.previous` holds the last good copy. If the game opens that copy, it tells you on the title screen.
It keeps a damaged file in the same folder. If saving fails, the game warns you and tries again.

If the game finds a newer save, it leaves saving off. To replace it, pause and press **V** twice
within five seconds, or press **Y** twice on a controller. Press **N** twice within five seconds while paused to start a new game.

If you get stuck in Paris, pause and click **Free me** or press **F**. On a controller, use the directional pad to select **Free me** and press **A**.
The game looks for a clear pavement within 60 m. If it finds one, you return on foot.
It costs nothing. Lose the police first and wait 30 seconds between uses.

## Tests

`zsh tools/check.sh` checks Swift, plan geometry and loading, sound, settings, formatting, shop text and house fronts.
It needs no downloads, window or graphics device. It checks the survey and the sound pack too if present.
Logs go in `.out/check/`. Use `PANAME_JOBS=3 zsh tools/check.sh` on a busy Mac. Let it finish before building.
Run just the plan tests with `zsh tools/plan.sh` or choose groups with `zsh tools/plan.sh flat loader`.

After building the district, use the first five commands below. The last one needs the small build above.

```sh
PANAME.app/Contents/MacOS/Paname --sound .out/sound
PANAME.app/Contents/MacOS/Paname --test .out/settings settings
PANAME.app/Contents/MacOS/Paname --test .out/saves town saves
PANAME.app/Contents/MacOS/Paname --test .out/look town look
PANAME.app/Contents/MacOS/Paname --test .out/story town story:service
.out/Small.app/Contents/MacOS/Paname --test .out/walk walk
```

The sound checks need no speaker. `settings` tests preferences, menus, launch checks, reports, saves and exit status in isolation.
`town saves` checks old saves and ten places to try **Free me**. `town look` checks the interface in both languages.
`town story:service` plays the first chapter. These and `walk` use the GPU. The walk takes pictures.
Without the downloads, seven checks of heads, hair and beards in `walk` fail. In `drive`, a car can still shake against a wall.

`--test <folder> <scenario>` prints a summary. Exit 0 means at least one check ran and all passed.
Exit 1 means a failed check, early stop or no checks, including measurement runs that only print figures.
Exit 2 means an unknown scenario. See [the test guide](ARCHITECTURE.md#finding-a-test).

## Data and credits

[tools/get-data.sh](tools/get-data.sh) checks byte counts and SHA-256 against [tools/data.txt](tools/data.txt).
These are the five downloads. Keep the packs with their credits and all five files out of Git.

| Release | Files |
| --- | --- |
| `data-1` | `plans/sixth-1.plan` |
| `scans-2` | `scans/scans.pack` and `scans/CREDITS.txt` |
| `sounds-1` | `sounds/sounds.pack` and `sounds/SOUND-CREDITS.txt` |

The build copies the sound pack and its credits together. Without the pack, the game uses sounds made in code.
Run `PANAME_SOUNDS=off PANAME.app/Contents/MacOS/Paname` to hear that version.
See [how to make a sound pack](sounds/README.md).

The small map can generate its own surfaces, objects and people.
[The packing tool](tools/pack.sh) takes a JSON recipe, a folder of source assets and an output file.

| Data | Source and licence | Credits |
| --- | --- | --- |
| Surfaces and objects | Poly Haven and ambientCG, CC0 | `scans/CREDITS.txt` |
| People and motion | Microsoft Rocketbox, MIT | `scans/CREDITS.txt` |
| Modified sports car model | Car Concept, CC BY 4.0 | `scans/CREDITS.txt` |
| Recordings | CC0, public domain and CC BY 3.0 | [Recipes](sounds/recipes), `sounds/SOUND-CREDITS.txt` |
| Recorded strides | 100STYLE, CC BY 4.0. The clips were cut, resampled and fitted to the game's skeletons. | [Movement credits](movement/CREDITS.txt) |
| Surveyed district | City of Paris and Apur, Open Database License 1.0 | [Map credits](tools/MAP-CREDITS.txt) |
| House numbers | City of Paris, Open Database License 1.0 | [The list itself](content/addresses.txt) |
| Heights, terrain and gardens of the whole 6th | IGN (BD TOPO, RGE ALTI), Licence Ouverte 2.0 | [Map credits](tools/MAP-CREDITS.txt) |

To try the fallback models with a packed app, run `PANAME_SCANS=off PANAME.app/Contents/MacOS/Paname`.

The [Credits menu](Sources/Menus.swift) gives a summary. The app keeps detailed credits in `Contents/Resources/`.
The build adds the movement and recording credits to its copy of `CREDITS.txt` and includes the separate files too.

[The Paris importer](tools/paris-import.sh) uses local survey files. By default the full district needs
`data/`, `data1/`, `ign/` and `area6.geojson`. It writes the plan and a text file with sources and licences.
Keep both available with a release that uses that layout. The game invents shop names and interiors.

Required Notice: Copyright Paul-HenriBJT (https://github.com/Paul-HenriBJT)

The licences in the table cover the data only, and each part keeps its own. The guides, the pictures and the
project's own texts and measurements in `content/` are under the same licence as the code.

See the [architecture guide](ARCHITECTURE.md) and [contribution guide](CONTRIBUTING.md).
