# Contributing to PANAME

See the [help list](HELP-WANTED.md), [pick a first task](FIRST-TASKS.md) or open an issue to talk about an idea.
[Make your own story](MAKE-A-STORY.md) shows how to write a mission. AI agents start with [AGENTS.md](AGENTS.md).
Check open issues and pull requests first. For more than an evening of work, discuss the idea in an issue before starting.
For a fault, say where you were and how to see it again.
Please follow our [code of conduct](CODE_OF_CONDUCT.md).
Report [security problems](SECURITY.md) in private.

## What we accept

- You can send a sketch, [house photo](PHOTOS-WANTED.md), recording, tune, translation or story in an issue.
  Say what a player would notice. For a new district, vehicle, quest or port, see [where to start](HELP-WANTED.md).
- Compare your change with the street, people or menus beside it. It should look at home there.
  Keep 60 pictures a second on an M3 Pro. For work that affects speed, give figures for the same view before and after.
  If you have a different Mac, name it and ask for an M3 Pro check.
- Keep code easy to read. Run `zsh tools/check.sh` and the tests for your change. Leave no new faults.
- Follow the real streets. Invent shop names, brands and characters. Keep signs and objects attached to something.
  No floating or glowing street markers.
- Make your own work. Take nothing from another game. For anything you add, give the maker, source, licence,
  changes and required credits. Only send work we can share and change under its terms.
- If a tool generated any part, name the tool and model in your pull request. Say which files or parts it made,
  what you changed, what you checked and how you may share the result. The same rules apply.
- Never reward killing a passer-by. No children, real people or sexual content in the game.
- Paul-HenriBJT reviews the change, can ask for edits or decline it with a reason, and has the last word,
  above all on the look, the driving and the story. Nothing goes in without that yes.
- PANAME has public code, free for non-commercial use under [PolyForm Noncommercial 1.0.0](LICENSE.md).
  By sending a change you agree that it is shared under the same terms.

## Change a shop sign

Use an Apple silicon Mac with macOS 14 or later and Metal ray tracing.
Needs 8 GB, 16 GB recommended; a fast drive takes about 5 GB.
Install Python 3 and Xcode 16 or later with the Metal compiler. Open Xcode once.
Run these commands in the project folder. See [Build and play](README.md#build-and-play) if you work from a fork or a ZIP.

```sh
zsh tools/get-data.sh
zsh build.sh
open PANAME.app
```

Quit the game. Take a picture of a bakery near the start. The picture tool looks for a wide shop with a clear viewpoint.

```sh
open "$(tools/picture.sh shop-9 14 clear)"
```

Open [content/shops.txt](content/shops.txt) as plain UTF-8 text. Change `9 | BOULANGERIE` to `9 | LE FOUR À LUNES`.
Keep the number and the bar. This changes every bakery using that choice.
Adding or reordering choices can change which sign a neighbour gets.

```sh
zsh build.sh
open "$(tools/picture.sh shop-9 14 clear)"
zsh tools/check.sh
```

Compare the pictures. Each run writes a new JPEG under `.out/pictures/`.
The path goes to standard output. Progress goes to standard error.
For an Xcode build, run `open "$(PANAME_APP=.out/xcode/PANAME.app tools/picture.sh shop-9 14 clear)"`.

Try `tools/picture.sh "Pont Neuf" 18 rain` or `tools/picture.sh 1090 590 12 0.3`.
Quote a name with spaces. See [TownPlaces](Sources/TownPlaces.swift) for named views.
Coordinates are metres east and south in the plan. Hour ranges from 0 up to 24, excluding 24.
Use `clear`, `rain` or a rain strength from 0 to 1. The defaults are 14 and clear.

Send a focused pull request. Describe the change, how to reproduce it and which checks ran.
Attach the two pictures for a visual change. Leave large data, builds, logs and pictures out of Git.

## Correct a house

Know a street of the 6th? Look for its file in [content/fronts](content/fronts).
The entries describe storeys, windows, balconies, shutters, shops and colours. Horizontal positions are in metres from the left end of the wall.
[The guide](tools/fronts/README.md) explains the words. Stand in front of the house in the game, find its entry
through the position in its `front` line (metres east and south, as in the picture command), change it and check it.

```sh
zsh tools/check.sh --fronts-only
zsh build.sh
open "$(tools/picture.sh 1090 590 12 clear)"
```

See [Photos wanted](PHOTOS-WANTED.md) for where to look. Use your own measurements or pictures you may use.
Keep photos out of Git and leave real shop names out of the game. When you settle a guess, update the note above
the `front` line and run `python3 tools/photos-wanted.py`. Review the changes to the list.

## Change the interface

Read [the look guide](design/LOOK.md) and [find the right file](ARCHITECTURE.md#interface).
Use the existing colours in `Paper`. WHOEVER is white on ink, PANAME is rose on white, and menu choices sit on white sheets.
Write player text with `L("français", "English")`. Compare both languages and keep the selected row clear.

```sh
PANAME.app/Contents/MacOS/Paname --test .out/look town look
PANAME.app/Contents/MacOS/Paname --test .out/options looks
PANAME.app/Contents/MacOS/Paname --test .out/map town names
```

The first checks the look in Paris, the second shows settings and quality, the third checks signs and map labels.
Two checks in `town names` fail today: about a third of the crossings
have no street sign yet, and the check does not find most of the plates in the loaded fronts.

## Bring a sound

The game uses recordings alongside sounds made in code. The data script fetches `sounds/sounds.pack` and
`sounds/SOUND-CREDITS.txt` from `sounds-1`. Keep both out of Git. To offer a sound, attach a ZIP of your own recording
to a public issue. Give the place, time, source, permission and licence. Leave out music and identifiable voices.
For music, send your own work separately. Follow the [recording guide](sounds/README.md) for formats, licences and credits.

With the app closed, run each command in turn. Listen at the same spot and hour with the same volume settings.

```sh
PANAME.app/Contents/MacOS/Paname --sound .out/sound
PANAME.app/Contents/MacOS/Paname
PANAME_SOUNDS=off PANAME.app/Contents/MacOS/Paname
```

The first runs audio checks without a speaker. Quit between the two listening runs.
The last plays the sounds made in code. To try another pack, give `PANAME_SOUNDS` its full path.

## Try a street object

[Hydrant.swift](Sources/Hydrant.swift) builds a small cast-iron hydrant from triangles.
Read the comments, then look at `pieces` in [Street.swift](Sources/Street.swift) for the camera and placement.
Only that development scenario places the example. It works with the small map.

```sh
EDITION=small zsh build.sh .out/Small.app
.out/Small.app/Contents/MacOS/Paname --test .out/pieces pieces hydrant
```

Read [the engine guide](ARCHITECTURE.md) to locate other objects. Add an entry there for each new file.

## Where help matters most

- Turn a repeatable bug into a small test. Good examples are a foot sliding on a kerb, a vehicle caught in a wall or a gap between town squares.
- Help readers follow the code. Explain units, coordinate systems and why a calculation needs a particular limit.
- Measure slow frames and memory use. Give the scenario, window size, Mac model and the figures before and after your change.

Keep changes focused. Separate layout changes from changes to game behaviour.

## Check your work

Run `zsh tools/check.sh` from the root. Look in `.out/check/` for a log per group.
On a busy Mac, use `PANAME_JOBS=3 zsh tools/check.sh` and `PANAME_JOBS=3 zsh build.sh`, one at a time.
For a type check alone, run

```sh
mkdir -p .out/mc
xcrun swiftc -typecheck -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 \
    -module-name Paname -module-cache-path .out/mc Sources/*.swift
```

Run `zsh tools/plan.sh` for changes to plan geometry, routing or loading. For sound or gameplay, rebuild the app and run the relevant [tests](README.md#tests). Say which checks you ran. For a visual change, include a pair of pictures taken from the same place.

For layout work, use four spaces and keep lines within 140 columns. Keep each statement on its own line. Keep comments with the
code they explain. Leave string literals intact.

```sh
xcrun swift-format format --in-place --configuration .swift-format Sources/World.swift
tools/samecode.sh
```

Replace the example file with the one you are editing. The check needs Git, Python 3 and a Swift toolchain with SwiftParser and SwiftSyntax in its host libraries. It compares **all** Swift files in `Sources/` with HEAD. Use it for a layout-only change. It checks tokens, comments, strings and compiler parse trees. Review comment placement by eye too.

Keep generated Paris plans out of Git. See the [data notes](README.md#data-and-credits) for the files that go with them.
