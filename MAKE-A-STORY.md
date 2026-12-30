# Make your own story

A printer has spilled ink on a poster. Can Zélie turn the blot into something worth printing?

You can start with half a page in a GitHub issue. Tell us who asks, where they wait, what you do,
what can go wrong and how it ends. Give the person a reason to be on that street and a line only they would say.
For help writing the code, give your AI [AGENTS.md](AGENTS.md) and this guide.

## Try Ninon's mission

The [example patch](examples/ninon.patch) adds **Ink Blot** to PANAME 0.1.22.
Use a clean copy of that version. Follow [Build and play](README.md#build-and-play) to get the Paris data.
Quit the game, then run these commands in the project folder.

```sh
git apply --check examples/ninon.patch
git apply examples/ninon.patch
zsh build.sh
open PANAME.app
```

1. Finish **Service Included**. When you have no mission or delivery in progress, press **M**.
   Look for an upright pale rose triangle at **14 Rue de Buci**. Walk up to Ninon and press **E**.
2. Follow the rose route to the downward triangle at the gallery, **30 Rue de Seine**.
   Stand at the door on foot and press **E** to inspect the blot. The poster is described in dialogue.
3. Press **E** for ears or **J** for a beak. Return to Ninon and press **E**.
   You get a cat or a crow in the last exchange and €25 either way. The bistro debt stays the same.

The extra chapter is optional. It comes last in the list, so the card calls it chapter 8.
To remove it, quit and run the commands below before making any other edits to those lines.

```sh
git apply -R --check examples/ninon.patch
git apply -R examples/ninon.patch
zsh build.sh
```

The main story keeps its progress. When the game reads a save with a chapter it doesn't know,
`StoryState` keeps the chapter name in `others`. Put the patch back and it can recognise `ink` again.

## How a mission fits together

Line numbers below refer to **0.1.22 after applying the patch**. Look in [Story.swift](Sources/Story.swift) first.

- Append a case to `Chapter` (line 6). Give it a short, stable name for saves.
  In `needs` (line 12), `.ink` requires `.service`. No other chapter requires `.ink`.
- Pair a speaker with a door in `giver` (line 101). `places.first` is the door from the first meal delivery.
  `post` finds a space beside it. `meet` brings Ninon back when you return.
- Write the chapter in `mission` in [StoryBill.swift](Sources/StoryBill.swift), starting at line 15 for `.ink`.
  The local `make` helper takes the title, subtitle, pay, opening lines, steps and closing lines.
  It takes the title as an expression so the chapter card can also show its French name.
- Write each line as `(speaker, L("français", "English"))`. Speaker 0 is Zélie. Use `who.rawValue` for the giver.
  A step has text, an optional action on entry and a check each game update. It can continue, finish or fail.
- [Missions.swift](Sources/Missions.swift) runs those steps. Press **J** within 45 seconds of a failure
  to restart at the giver. Finishing pays the reward, records the chapter and requests a save.

## Building blocks

| What the player does | In `Story.swift` | In `Missions.swift` |
| --- | --- | --- |
| Goes somewhere, on foot or in a particular vehicle | | `M.go` |
| Gets into a particular car | | `M.board` |
| Walks up and presses **E** | `hand` | |
| Brings a hot meal to a waiting customer | `serve` | |
| Chooses with **E** or **J** | `choose` | |
| Loses the police | | `M.lose` |
| Shakes off pursuers in cars | `shake` | |
| Fights attackers | | `M.beat` with `M.thug` |

Use `say` for dialogue, `park` for a car at the kerb, `chaser` for a pursuing car and `dusk` for a change of hour.
For a new kind of step, see `race` in `StoryBill.swift`.

## Find a place

```sh
PANAME.app/Contents/MacOS/Paname --test .out/places town "places:Rue de Buci;1366,255"
```

Keep the quotes. The street search prints road points and up to 14 doors. The pair of numbers asks for
a nearby walking spot and road, in metres east and south. For a new door, add it to `Places` (line 74)
and the initialiser below it. The `door` helper at lines 81–82 tries the address first, then the nearest door to the coordinates.
Check the address printed by the story test and walk the route yourself.

## The example, step by step

Here is the whole new case from the patch. Each attempt starts with a fresh `cat` variable.
`choose` passes `true` for the first answer. The last closure reads the answer when you finish.

```swift
case .ink:
    let printer = who.rawValue, gallery = places.gallery
    var cat = false
    return make(
        L("TACHE D’ENCRE", "INK BLOT"), L("Une affiche à sauver", "Save the poster"), 25,
        [
            (printer, L("Une goutte d’encre sur mon affiche !", "I spilled ink on my poster!")),
            (0, L("On peut en faire un dessin.", "We could turn it into a drawing.")),
            (printer, L("Va voir l’épreuve à la galerie.", "Go look at the proof at the gallery."))
        ],
        { [unowned self] in
            [
                hand(
                    L("Examinez l’affiche · ", "Inspect the poster · ") + gallery.address,
                    L("Regarder la tache", "Look at the blot"), { gallery.stand }
                ) { [unowned self] in
                    say([(0, L("Une boule noire sur un toit…", "A black ball on a rooftop…"))])
                },
                choose(
                    L("Que dessiner ?", "What will you draw?"),
                    L("Deux oreilles", "Two ears"), L("Un bec", "A beak")
                ) { cat = $0 },
                hand(
                    L("Retournez voir Ninon · ", "Go back to Ninon · ") + d.address,
                    Story.talk(.ninon), { [unowned self] in meet(.ninon, post(d)) })
            ]
        },
        {
            cat
                ? [
                    (0, L("Un chat sur le toit.", "A cat on the roof.")),
                    (printer, L("Je lui ajoute des moustaches.", "I’ll give it whiskers."))
                ]
                : [
                    (0, L("Un corbeau sur le toit.", "A crow on the roof.")),
                    (printer, L("Il lui manque un fromage.", "All it needs is a piece of cheese."))
                ]
        })
```

## Add a person

Here is Ninon in [Crowd.swift](Sources/Crowd.swift), line 669. `body` selects a scan.
`on` lists the clothes over it. See [Wardrobe.swift](Sources/Wardrobe.swift) for clothes and [Hair.swift](Sources/Hair.swift) for hair.

```swift
static let ninon: Persona = {
    let fit = Fit(body: "f08", top: cream, legs: navy, shoes: brown, on: [w(.jacket, rust, 1, open: 0.5)], ages: 35...38)
    var p = person(91, fit, 2, true)
    p.name = "ninon"
    p.style = .bob
    p.hair = V3(0.09, 0.035, 0.018)
    return p
}()
```

Keep these entries in step. The same number picks a name and a colour on two maps and in the dialogue.

| File and lines | What the patch adds |
| --- | --- |
| [Story.swift](Sources/Story.swift) 61, 120, 204 | Append `ninon` to `Who`, write the prompt in `talk` and give `bring` her own look. The default look is Gustave's. |
| [Missions.swift](Sources/Missions.swift) 27–30 | Append her name at index 5 and connect her `Look` to `Crowd.ninon`. |
| [CutPaper.swift](Sources/CutPaper.swift) 355 | Append `mix(rose, white, 0.25)` to `Paper.people`. [LookTest.swift](Sources/LookTest.swift) 215–218 checks the count and contrast on ink. |
| [Game.swift](Sources/Game.swift) 278 | Prepare her with the rest of the cast. |
| [Sketch.swift](Sources/Sketch.swift) 116 and [PeopleTest.swift](Sources/PeopleTest.swift) 385 | Let the fitting and portrait tests find `ninon` by name. |

[HUD.swift](Sources/HUD.swift) uses that colour for the small map (466) and speaker name (601).
[MapDrawing.swift](Sources/MapDrawing.swift) uses it for the large map (246).
The key is in [TownMap.swift](Sources/TownMap.swift) at line 112. The story triangle points up.
The destination triangle points down. Keep both markers on the maps.

## See it and test it

With the patch applied and the game closed, run each command in turn.

```sh
zsh tools/check.sh
zsh build.sh
PANAME.app/Contents/MacOS/Paname --test .out/ink town story:ink
PANAME.app/Contents/MacOS/Paname --test .out/ink2 town story:ink:second
PANAME.app/Contents/MacOS/Paname --test .out/ninon portraits ninon
PANAME.app/Contents/MacOS/Paname --test .out/ink-look town look:map,names
```

[StoryTest.swift](Sources/StoryTest.swift) sets up the prerequisites, starts the mission, forces a failure,
retries and checks the save by reading it back. Lines 325–329 check the cat in the first run and the crow in the second,
Ninon's reply, the pay and the debt. Look for `story_ink_giver.jpg` and `story_ink_end.jpg` in each story folder.
The portrait test shows Ninon in different light. The last command checks the interface and colours.
Check each summary for at least one check and exit code 0. Try the actual chapter card in play too.

## What fits

Invent adults, brands and shop names. Use your own words. Keep children, real people, sexual content
and material from other games out of the game. Never reward killing a passer-by.
See [Contributing](CONTRIBUTING.md) before sending a change. Paul-HenriBJT decides what goes into the story.
You can make your own non-commercial version under the [licence](LICENSE.md).
