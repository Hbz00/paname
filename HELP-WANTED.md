# Where help is wanted

1. [Build the rest of Paris](https://github.com/Paul-HenriBJT/paname/issues/1).
   Start with a block of the 5th across Boulevard Saint-Michel. The aim is to reach all of Paris, then the inner suburbs.
2. [Photograph buildings in the 6th](https://github.com/Paul-HenriBJT/paname/issues/2).
   Try 16, 18 or 20 Rue de Seine. Hide faces, names and number plates. Photos are for reference only and never go into the game.
3. [Improve character models and animation](https://github.com/Paul-HenriBJT/paname/issues/3).
   Pick one face, hairstyle or awkward turn. Show five seconds before and after in the same light.
4. [Record sound effects for PANAME](https://github.com/Paul-HenriBJT/paname/issues/4).
   We still need screams, laughs, car crashes, radio jingles and a sound for the studio opening.
   Or send 20 seconds of a scooter or a shutter. Your own work, with permission under CC0 or CC BY.
5. [Fix the traffic](https://github.com/Paul-HenriBJT/paname/issues/5).
   Film ten seconds of a stuck car, name the junction and game hour, or help the drivers take turns.
6. [Add bicycles](https://github.com/Paul-HenriBJT/paname/issues/6).
   Cyclists already ride in traffic. Give the player a bike, guide a commuter along a cycle lane or build a cargo bike.
7. [Add more vehicles](https://github.com/Paul-HenriBJT/paname/issues/7).
   How should a tiny electric car, a motorbike or a delivery truck brake and take a tight turn?
8. [Put boats on the Seine](https://github.com/Paul-HenriBJT/paname/issues/8).
   The boats are moored. Help us steer under Pont Neuf or send a sightseeing boat past the quay.
9. [Build places we can walk into](https://github.com/Paul-HenriBJT/paname/issues/9).
   Pick a shop window in the 6th. Sketch the jazz club behind it, with a stage, a bar and a back exit.
10. [Join the story team](https://github.com/Paul-HenriBJT/paname/issues/10).
    Build on seven early missions. Write a conversation that makes the player stay in the car after arriving.
11. [Bring PANAME to more platforms](https://github.com/Paul-HenriBJT/paname/issues/11).
    It runs on Macs with Apple silicon. Help get one Paris street on screen on Windows, Linux or another system, or test early builds.

## Join a team

Open your number, read the comments and say which piece you'd like. One sketch, clip or line of dialogue can get you started.
An issue is a public conversation. A free GitHub account lets you join in.
For photos, follow [Photos wanted](PHOTOS-WANTED.md). For sound, see the [recording guide](sounds/README.md).
For a mission, try [Make your own story](MAKE-A-STORY.md).

For a smaller job, [First tasks](FIRST-TASKS.md) has six you can try without programming.
You can also give [the project](https://github.com/Paul-HenriBJT/paname) to [your AI helper](AGENTS.md) and ask “How can I help?”
Check the [issues](https://github.com/Paul-HenriBJT/paname/issues) and [pull requests](https://github.com/Paul-HenriBJT/paname/pulls)
before starting. Discuss work of more than an evening in the matching issue or open one if needed.

Read [Contributing](CONTRIBUTING.md) before sending work. Paul-HenriBJT decides what goes into this version.
You can also build and share your own, as long as it is non-commercial and keeps the [licence and notices](LICENSE.md).
PANAME has [public code, free for non-commercial use](LICENSE.md).

## No programming

- [Name a shop](https://github.com/Paul-HenriBJT/paname/issues/12). Pick a trade in [shops.txt](content/shops.txt).
  Send one line with short, invented French names. A narrow sign is a good test.
- [Measure speed on your Mac](https://github.com/Paul-HenriBJT/paname/issues/13). Turn on **Frames per second** in Settings.
  Watch a busy street for one minute and send the usual and lowest readings with the speed form.
- [Polish a translation](https://github.com/Paul-HenriBJT/paname/issues/14). Read a line in [StoryBill.swift](Sources/StoryBill.swift)
  aloud. Which French or English words would that character actually use?
- [Suggest a hidden view](https://github.com/Paul-HenriBJT/paname/issues/15). Check the 24 in [TownFinds.swift](Sources/TownFinds.swift).
  Tell us where to stand and which way to look. You can also correct a door number in [addresses.txt](content/addresses.txt).
- **Music.** Offer your own tune for a mission or pitch a new radio station.
  For a recording, confirm you made it, give the credits and grant permission to use and edit it under CC0 or CC BY.
- [Report a fault](https://github.com/Paul-HenriBJT/paname/issues/new/choose). Give the place, hour and steps to see it again.
  If a control or small text makes it hard to play, tell us what would help.

## Some code

Swift files below are in [Sources](Sources). See [Build and play](README.md#build-and-play) and [Tests](README.md#tests).

- [Explain the grey diamond](https://github.com/Paul-HenriBJT/paname/issues/16) in the map key.
  Compare `legend` in `TownMap.swift` with `MapDrawing.swift`, then try `town names`.
- [Leave a safe gap above Back](https://github.com/Paul-HenriBJT/paname/issues/17) in `SettingsPage.swift`.
  Try a click halfway between the last two settings in the isolated `settings` test.
- [Place a newspaper stand or poster column](https://github.com/Paul-HenriBJT/paname/issues/18) on a wide Paris pavement.
  See `Kerbside.swift` for the models. For a new object, try [Hydrant.swift](Sources/Hydrant.swift) and `pieces hydrant` on the small map.
- [Add a fourth station](https://github.com/Paul-HenriBJT/paname/issues/19) to the radio dial in `Game.swift` and tracks in `Synth.swift`.
  `Audio.broadcast` in `Audio.swift` skips composing a station when the pack supplies it. Test both ways.
- [Make room for another language](https://github.com/Paul-HenriBJT/paname/issues/20).
  Start with `L` in `Missions.swift` and `Settings.Language` in `Settings.swift`. Try five lines with English for missing translations.
- **Make play easier.** Try larger text or a way to change keys. Start in `SettingsPage.swift` and `Menus.swift`.
  Compare both languages with the [look guide](design/LOOK.md).
- **Try a new pastime.** Add a job alongside the four deliveries in `TownJobs.swift`, let the player sit at a café or try a photo mode.

## Much code

- [Reduce memory on a fast drive](https://github.com/Paul-HenriBJT/paname/issues/21). Measure the peak with `town trip`.
  Follow `Loader.step` into `Town.swift` and `TownTile.swift`. Use `town memory` for one view and `town churn` for jumps between places.
- **Find a slow crossing.** Use `town heavy` to find busy views. Compare the same `town speed` run before and after.
  Look in `Renderer.swift` and [Shaders](Shaders) for ways to keep 60 pictures a second on an M3 Pro at the same quality.
- **Study a fall.** Pick one landing in `drive falls` and follow the body to the ground in `FallSurface.swift`.
  Check the hands and knees against the pavement.
- **Work on the light.** Compare the same corner of the game in clear weather and rain.
  Pick one reflection, shadow or patch of wet stone in [Shaders](Shaders) and show what changes.
