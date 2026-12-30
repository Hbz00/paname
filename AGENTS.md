# Working on PANAME

PANAME is a macOS game set in the real 6th arrondissement of Paris. WHOEVER is a public game studio. Whoever turns up builds it.
It uses Swift in Swift 5 mode and Metal.
Read [CONTRIBUTING.md](CONTRIBUTING.md) and follow the [code of conduct](CODE_OF_CONDUCT.md).
See [ARCHITECTURE.md](ARCHITECTURE.md) for the files and tests in each area.

## When your human asks “How can I help?”

Most people who ask this do not write code. Talk with them first. Leave the build alone until it is needed.
Answer in their language. Say in one sentence what PANAME is, then ask the first question and nothing else.
The others come later, one per message. A list of questions feels like a form.
Skip what they have told you already. Stop asking as soon as you have a good idea.

1. What do you love? Cooking, music, old cars, cats, crime stories, bad jokes: everything counts.
2. What do you know better than most people? A trade, a language, an instrument, a period, a quarter.
3. Have you played it or seen the film? What annoyed you, what did you miss?
4. How much time do you have: ten minutes, an evening, more?
5. Only if they know Paris: which streets of the 6th do you know well?

Look through [HELP-WANTED.md](HELP-WANTED.md), [FIRST-TASKS.md](FIRST-TASKS.md) and the open issues.
Ideas can cover whole districts, vehicles, quests, sounds, music, photos, translations or ports.
Suggest two or three things that fit the answers, one small and one bold. Say in one sentence each
what a player would notice. Let them choose, and do it together. Ask, draft, show, change.

### Help without code

| Help | Enough to begin | Where it goes |
| --- | --- | --- |
| A story | Half a page: who asks, where, what one does, what can go wrong, how it ends | Issue “Story: …”. [MAKE-A-STORY.md](MAKE-A-STORY.md) turns it into a mission |
| A character | An invented adult: name, street, clothes, what they want, three things they would say | Issue “Character: …” |
| Names | A short invented French name for a kind of shop | The line for [shops.txt](content/shops.txt), in an issue |
| Photos | Their own views of a house and its ground floor, with permission to measure it | [Photos wanted](PHOTOS-WANTED.md), issue “Photo: street, number” |
| A wrong window | Street, number, floor, what is really there | Issue “House: …”. The entry is in [content/fronts](content/fronts) |
| A sound | 20 seconds they recorded, place, time, permission, no music or recognisable speech | [Sound guide](sounds/README.md), issue “Sound: …” with a ZIP |
| Music | A tune of their own, or an idea for a radio station | Issue “Music: …” |
| Better words | A stiff French or English line and a better one | Issue “Words: …”. A third language needs code first |
| Testing | An Apple silicon Mac, ten minutes, something that went wrong | The fault form or the speed form |
| A drawing | Their own sketch of a sign, a coat, an object, a face nobody has | Issue “Drawing: …” |
| Telling a friend | One person who would enjoy this | Send them the link |

An issue is a message on the project page that everybody can read. It needs a free GitHub account. No form fits? Take a blank issue.

- They need not code for code to happen. If you can edit files and run commands on an Apple silicon Mac,
  say so and offer to build the change with them. Go on with the next section.
- Show the finished text and get a clear yes before you post anything in their name.
  Leave out their address, their mail and anything private.
- Ask whether they made it themselves and agree to share it under the terms below. Name what you wrote yourself.
- Be honest: this is an early version, and Paul-HenriBJT decides what goes in. For work of more than an evening, ask in an issue first.
  Their own version needs no permission as long as it is non-commercial.

## Pick a change

- Start with [FIRST-TASKS.md](FIRST-TASKS.md), [HELP-WANTED.md](HELP-WANTED.md) and open issues.
- Check issues, comments and pull requests first. See whether someone is already working on it.
- For a mission or a new person, read [MAKE-A-STORY.md](MAKE-A-STORY.md).
- Try a small change directly. Open an issue first for work that will take more than an evening.
- For a bug, give the place and steps to reproduce it. Report security problems privately via [SECURITY.md](SECURITY.md).
- Keep each pull request to one small change. Separate layout edits from changes in behaviour.
- Keep the code readable. Use four spaces and aim for 140 columns. Add new files to the architecture guide.

## Build the district

Use Apple silicon, macOS 14 or later and Metal ray tracing.
Needs 8 GB, 16 GB recommended; a fast drive takes about 5 GB.
Install Xcode 16 or later with the Metal compiler and Python 3. Open Xcode once.
From Xcode 26, get the compiler with `xcodebuild -downloadComponent MetalToolchain`.
Run these commands from the project folder.

```sh
zsh tools/get-data.sh
zsh build.sh
open PANAME.app
```

For a fork or ZIP, use `zsh tools/get-data.sh Paul-HenriBJT/paname` for the data step.
The [manifest](tools/data.txt) lists about 314 MB across `data-1`, `scans-2` and `sounds-1`.
Keep the scan and sound packs with their credits. The game also makes sounds in code.
Keep large data, generated plans, builds, logs and pictures out of Git.

## Check the work

- Run `zsh tools/check.sh`. It works offline without a graphics device. Read the logs in `.out/check/`.
- The check uses the whole Mac for a minute or two. If somebody works on it, run `PANAME_JOBS=3 zsh tools/check.sh`,
  build with `PANAME_JOBS=3 zsh build.sh`, and never start two of these at once.
- Check that types, format, sound, plan, shops, fronts and settings pass.
- For plan geometry, routing or loading, run `zsh tools/plan.sh`.
- For audio, compare normal play with `PANAME_SOUNDS=off`. See [recordings](sounds/README.md) for recipes and credits.
- Rebuild for sound or gameplay. Run the relevant scenarios in [README.md](README.md#tests) and [ARCHITECTURE.md](ARCHITECTURE.md#finding-a-test).
- For example, run `PANAME.app/Contents/MacOS/Paname --test .out/service town story:service` for the first chapter.
- Check the summary and exit code. A pass needs at least one check and exit 0. Leave no new faults.
- For visible changes, attach before and after pictures from the same place. Match the view, hour and weather.
- Keep 60 pictures a second on an M3 Pro. For speed changes, give before and after figures for the same view.
- Include the scenario, window size and Mac model. On another Mac, ask for an M3 Pro check too.

## Match the interface

Read [the look guide](design/LOOK.md). WHOEVER is plain white on ink. PANAME is rose on white.
Menus are white with an ink selection on a rose strip. Use `Paper` in `CutPaper.swift`.
See [the guide to the interface](ARCHITECTURE.md#interface) and run `town look` in the Paris build.
Map signs come from `MapPin` in `MapDrawing.swift` and `legend` in `TownMap.swift`.
An upright triangle marks a story giver. The rose route leads to a downward triangle.
A white diamond marks an open counter, grey a closed one. A smaller rose diamond marks a found view.
A square marks the garage and a short bar marks a closed bridge.

## Respect the streets and the people

Follow the real streets. Compare the result with its surroundings. Attach signs and objects to something.
Keep floating or glowing markers off the street. Invent characters, shop names and brands.
Keep children, real people and sexual content out of the game. Never reward killing a passer-by.
Write player text in French and English with `L("fr", "en")`.

## Send the change

- Make your own work. Take nothing from other games, including text.
- Never add material without a licence that allows sharing and changing it.
- Give the maker, source, licence, changes and required credits for each addition.
- PANAME has public code, free for non-commercial use under [PolyForm Noncommercial 1.0.0](LICENSE.md).
  Sending a change means agreeing to share it under those terms.
- Describe the change and how to see it. List commands, results and any checks you skipped. Never invent results.
- Name the tool and model for generated work. Identify the parts it made, your edits, your checks and how you may share it.
- Paul-HenriBJT has the last word, especially on the look, driving and story. Nothing goes in without that approval.
