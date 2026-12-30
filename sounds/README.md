# Recordings for PANAME

The game makes every sound in code, and any of them can be replaced by a recording. All recordings lie in one file, `sounds.pack`. If the file is missing or damaged, the game says so in its log and goes on with the sounds made in code.

This folder holds the recipes: which piece of which recording becomes which sound. The recordings themselves are not in the repository.

## Making the pack

    tools/soundpack.sh <folder of recordings>

This reads all recipes in `sounds/recipes`, cuts, filters and levels the recordings, and writes `sounds.pack` and `SOUND-CREDITS.txt` into this folder. A second word names another place for the pack. `build.sh` puts both into the app. To try a pack without building:

    PANAME_SOUNDS=/path/to/sounds.pack <the game>

`PANAME_SOUNDS=off` turns recordings off.

`tools/soundpack.sh look <recording> [from] [to]` finds single sounds, such as steps, in a long recording and prints where they start and end, ready for `cuts`.

WAV, AIFF, CAF, FLAC, MP3 and M4A can be read. The Mac cannot read Ogg files. Turn them into WAV first:

    ffmpeg -i sound.ogg sound.wav

## Finished sounds: one table

Sounds that need no cutting go into a folder of their own, together with `table.csv`. `sounds/made/table.csv` is such a table, with every name of the game and no sounds yet. Put files beside it that are called `walk.0_1.wav`, `walk.0_2.wav` and so on, or write other names into the table, then

    tools/soundpack.sh table sounds/made <folder of recordings>

makes the pack from the recipes and the table. What the table names takes the place of the recipes. **A name without a file keeps the sound it has today**, so the table can be filled bit by bit. With `-` instead of the folder of recordings the recipes are left out, and all other sounds are made in code.

| column | meaning |
| --- | --- |
| `name` | the name in the game: a short sound with its kind, `walk.0`, or a reel, `city.quay.day`. The row `*` says what counts for all rows that leave it out |
| `files` | one or more, with `;` between them; `*` stands for anything. Several files are several versions. In the folder of the table or below it |
| `loudness` | decibels louder or quieter than the game would play it. Empty: 0. All files are brought to the same loudness first |
| `distance` | `far`: this row is for more than 40 m away, another row holds the near ones. Empty or `near`: for every distance |
| `loop` | `yes`, `no`, or `exact` for a file that already goes round without a seam. Empty: as the name needs it |
| `pitch` | how far the pitch may change each time, in semitones up and down. Empty: as the game does it, half a semitone for most |
| `author`, `licence`, `page` | who made it, under which terms, and where it is or how it was made. All three are needed |
| `layer`, `bar`, `note` | as in a recipe |

Silence before and after a short sound is cut off. Everything unclear stops the builder and names the line: an unknown name, a file that lies elsewhere, a word where a number should be.

`tools/soundpack.sh names` prints all names.

## Where recordings may come from

Only CC0, public domain, CC BY (1.0 to 4.0), or made for PANAME. Not NC (no selling), ND (no changes) or SA (same licence). The builder stops if a source has no author, no page or no licence, or one that is not on this list. If a file `source.json` lies beside the recording and names another licence, it stops as well. Everybody named here appears in the credits.

Do not use recordings in which somebody can be understood or recognised, and none of music that belongs to someone.

## A recipe

One file for each group of sounds, for example `sounds/recipes/steps.json`:

```json
{
  "about": "Steps on stone slabs, and the boulevard by day",
  "sources": {
    "slabs": {
      "file": "steps-slabs/sound.wav",
      "title": "Leather shoes on a stone floor",
      "author": "A. Name",
      "page": "https://example.org/recordings/123",
      "licence": "CC BY 4.0"
    },
    "boulevard": {
      "file": "boulevard/sound.wav",
      "title": "Boulevard Saint-Germain at noon",
      "author": "B. Name",
      "page": "https://example.org/recordings/456",
      "licence": "CC0 1.0"
    }
  },
  "entries": [
    { "from": "slabs", "sound": "walk", "sub": 0, "cuts": [[1.20, 1.52], [2.04, 2.37], [2.91, 3.22]], "highpass": 60 },
    { "from": "boulevard", "reel": "city.boulevard.day", "start": 12, "end": 132, "highpass": 40 }
  ]
}
```

`file` is relative to the folder of recordings. Every word is checked: a misspelt one stops the builder.

An entry makes either short sounds (`sound`) or one long recording (`reel`).

| word | meaning |
| --- | --- |
| `from` | the name of a source |
| `sound`, `sub`, `layer` | which sound of the game, which kind of it (0 if left out; `[0, 2, 7]` for several kinds at once), and which layer (0 to 3) |
| `reel` | the name of a long recording |
| `start`, `end` | the piece, in seconds |
| `cuts` | several pieces at once, each becomes one version of the sound. A third number is the strike: `[7.27, 7.80, 7.30]` |
| `strike` | when it strikes, in seconds of the source. Left out, the builder finds it: the first moment within 12 dB of the peak. In a step whose toe is louder than its heel, that is too late |
| `gain` | `"group"`: all versions together are brought to the same loudness, and each keeps its own difference, at most 4 dB. `"each"`: every one is brought there alone. Sounds use `group` if nothing is said, reels `each`. Reels of one group share everything before the last dot of their names; use it for the layers of one piece of music |
| `trim` | decibels on top, for example `-3` |
| `highpass`, `lowpass` | in Hz. Without it, everything below 30 Hz (reels: 20 Hz) is taken out |
| `fade` | `[in, out]` in seconds; 0.002 and 0.03 for sounds, 0.005 and 0.5 for reels that do not go round |
| `loop` | `true`: it goes round. Reels do if nothing is said, sounds do not |
| `cross` | how many seconds of the end are laid over the beginning when it goes round: 2 for reels, 0.1 for sounds. 0 for music that already fits together |
| `side` | `"left"`, `"right"` or `"both"`: which side of a stereo recording |
| `mono` | `true`: a reel with one channel. Right for anything that sounds from one spot, such as a fountain |
| `bar` | for music: length of one bar in seconds. A new theme begins on the next bar |
| `clean` | `true`: turns the background down where nothing sounds, by up to 22 dB. For steps and other short sounds with a little hiss |
| `note` | anything you want to say about it |

Several recordings may share one name: `cafe.inside`, `cafe.inside.2`, up to `.9`. Each café keeps its own, and another visit to a side street may bring the other one. Music and the songs of the radio have no such versions.

The game sets how loud everything is, from the level of the real thing in decibels. So all recordings are brought to the same loudness here, and a recording that was made too quietly does no harm.

## What makes a good cut

* A short sound is at most 6 seconds long, a bell, a shutter and whatever goes round at most 14. Anything longer is a reel.
* Leave 20 to 50 ms before the strike, so that nothing is cut off. The game knows where the strike is and starts early.
* The background should be 45 dB below the peak for steps, cups and other small sounds. The builder names those that are not.
* Several versions, none like the other: 12 for steps, 6 for blows and objects, 8 for each strength of a crash. A horn, a bell and a signal need only one.
* City recordings: no single event that one would notice when it comes round again, one to three minutes long, stereo.
* If there is a recording for a kind (`sub`), the sounds made in code for the same kind are not used any more. So one version alone is worse than none.
* Layers are played together. Each is drawn on its own, so three soles and three heels make nine steps.

## Trying it

    .out/check/audio .out/check/sound file:sounds/sounds.pack

looks at a finished pack: enough versions, none alike, all about equally loud, no seam, nothing that comes round too soon. `tools/check.sh` does it as well. All short sounds together may take 70 MB of memory; long recordings are read from the disk and hardly take any.

## Short sounds

| `sound` | `sub` |
| --- | --- |
| `walk`, `run` | one's own steps by ground: 0 stone slabs, 1 asphalt, 2 cobbles, 3 iron grating, 4 gravel, 5 grass, 6 wooden boards, 7 floor of a shop |
| `step` | steps of other people: ground times 3, plus 0 trainers, 1 leather soles, 2 heels |
| `splash`, `scuff`, `cloth`, `land` | a step in a puddle, a sole that drags, clothes, landing after a jump |
| `man`, `woman` | talk that nobody can understand, 0 to 8: nine different voices |
| `laugh`, `shout`, `gasp`, `scream`, `pain`, `effort`, `breath`, `order` | 0 man, 1 woman. `effort`: a blow or a jump; `breath`: out of breath; `order`: police |
| `cup`, `spoon`, `glass`, `cutlery`, `chair`, `steam` | cafés |
| `coo`, `wings`, `chirp`, `note` | pigeon, its wings, sparrow, blackbird (whole verses; `note` 1: a high end) |
| `bell` | 0 light, 1 heavy |
| `shopdoor`, `chime`, `shutter`, `relay`, `knock` | door of a shop, its bell, its shutter, a traffic light that switches, its signal for the blind |
| `door` | car doors: size times 2 (0 car, 1 van or bus, 2 sports car), plus 0 closes, 1 opens |
| `starter`, `tick`, `tock`, `airbrake`, `busdoor`, `thump`, `squeal` | starter, indicator on and off, air brake, doors of a bus, a load that shifts, brakes that squeal |
| `horn` | kind times 2, plus 0 short, 1 long. Kinds: 0 to 6 seven horns of cars, of which every car keeps one, 7 bus, 8 scooter |
| `kerb`, `hole` | 0 front wheels, 1 rear wheels over a kerb; a manhole cover |
| `crash` | at 0: 3, 1: 6, 2: 12, 3: 24 metres a second |
| `shards`, `debris`, `scrape`, `crunch`, `body`, `cooling` | glass, falling parts, metal on metal, sheet metal, somebody hits a car, a hot engine ticks |
| `prop`, `fall` | something is run over, and lands: 0 iron table, 1 cane chair, 2 bin, 3 parasol, 4 flower pot, 5 planter, 6 crates, 7 cardboard, 8 bin with a bag |
| `shot` | 0 near, 1 far |
| `empty`, `draw`, `casing`, `flyby` | the pistol is empty, is drawn, its case on the ground, a bullet passes |
| `impact` | a bullet hits 0 stone, 1 glass, 2 sheet metal, 3 earth or wood |
| `boom`, `punch`, `whoosh`, `drip` | explosion, blow, blow that misses, a drop |
| `water` | goes round: 0 a jet, 1 a large fountain |
| `fire`, `alarm`, `freewheel` | go round: a burning car, a car alarm, the freewheel of a bicycle at about 30 clicks a second |
| `thud` | somebody falls to the ground |
| `bikebell`, `bikebrake` | bicycles |
| `signal` | signals of the game: 0 step reached, 1 money, 2 failed, 3 done, 4 menu |

## Reels

| name | used for |
| --- | --- |
| `city.<place>.<time>` | the hum of the town. Places: `boulevard`, `street`, `square`, `quay`, `garden`, `courtyard`. Times: `day` from 7, `noon` from 12 to half past 13 for places with bells, `evening` from 19:30, `night` from 23. Stereo. `city.<place>` alone is used for the times that are missing |
| `rain.street`, `rain.awning` | rain all round, stereo; the same under the cloth of a café |
| `birds.sparrows` | mono, a flock in a tree; without it single `chirp`s |
| `thunder` | far away while it pours; `"loop": false` |
| `water.jet`, `water.fountain`, `water.river` | mono, sound from where the water is |
| `metro.entrance`, `metro.grating` | mono, at the stairs of a station: people and trains, and only the air of the tunnels after the last train |
| `cafe.terrace`, `cafe.terrace.evening`, `cafe.inside` | mono, voices of many people, none of them to be understood |
| `bells.light`, `bells.heavy` | a church rings before mass; do not go round |
| `radio.0`, `radio.1`, `radio.2` | the stations of the car radio |
| `radio.0.jingle`, `radio.0.speaker` | between two songs, 50 seconds after the station is tuned in and then every 130: first the jingle, then somebody speaks. `"loop": false`. Up to `.9`, so that it is another one each time |
| `music.<theme>.0` to `music.<theme>.3` | up to four layers of a piece of music, all of the same length |
| `sting.<name>` | a short piece of music that is played once; `"loop": false`. The game asks for `sting.opening` when its first page shows, `sting.mission` when a job starts, `sting.done` and `sting.failed` when it is over. Without the last two the signals 3 and 2 sound |
