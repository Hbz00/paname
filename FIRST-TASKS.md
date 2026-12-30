# First tasks

The first six tasks need no programming. Looking for a number from X? [Find your challenge here](HELP-WANTED.md).
The task numbers below belong to this guide. Links marked **issue** take you to the matching discussion.
Check issues and pull requests first. Comment with the piece you want.
If you find no match, [open an issue](https://github.com/Paul-HenriBJT/paname/issues/new/choose).
Someone with a Mac can try your idea in the game.

The files below are in [Sources](Sources) unless a path says otherwise.
Follow [Build and play](README.md#build-and-play). Rebuild after edits, then run the test for your task.
For example, replace `town jobs` with `looks` or `town names` in this command.

```sh
PANAME.app/Contents/MacOS/Paname --test .out/try town jobs
```

For **small** tests use the [small build](README.md#xcode-and-other-builds).
After a change to a street object or sign, rebuild the small app too.

```sh
EDITION=small zsh build.sh .out/Small.app
.out/Small.app/Contents/MacOS/Paname --test .out/try pieces kiosk,kiosk_close
```

Test pictures go into the folder after `--test`. Use a different folder for the second run.
`tools/picture.sh` prints the name of a new JPEG each time. Keep the same place, hour and weather.
Follow the [contribution rules](CONTRIBUTING.md#what-we-accept) and the [look guide](design/LOOK.md).
Use real places, invented names and your own work. Keep markers off the street.

## Without programming

### 1. Name a bakery
The Paris bakery sign says BOULANGERIE. Replace the word under key `9` of [shops.txt](content/shops.txt)
with a short invented French name. `ShopWords.read` in `ShopWords.swift` checks the text.
Compare `tools/picture.sh shop-9 14 clear` before and after rebuilding. All letters must fit on the board.
Keep the number and separator. Leave the other rows alone. You can also send just the new line.
For butchers, fishmongers and cheese shops, see [issue 12](https://github.com/Paul-HenriBJT/paname/issues/12).

### 2. Name the newsstand
Give the small map's JOURNAUX stand a name of its own. Edit only `kiosk` in `content/shops.txt`.
In `Textures.swift`, `objects()` paints the text. In `Kerbside.swift`, `kiosk()` builds the stand.
Run **small** `pieces kiosk,kiosk_close`. Check the name fits in `kiosk.jpg` and `kiosk_close.jpg`.
Keep PRESSE on the side and leave the magazines alone.
Placing the stand in Paris is a separate job in [issue 18](https://github.com/Paul-HenriBJT/paname/issues/18).

### 3. Count the slats in the garden
Does a green chair by the big Luxembourg basin look like the one in the game?
Up close, `chair` in `TownGarden.swift` gives it five seat slats and three back slats.
Ask for a picture or run `town garden` and find `garden_chairs_110.jpg`. Compare with one chair on site.
Send the date, spot, chair type and counts with your own sketch. Leave people out.
Do not move any chairs or change the model.

### 4. Measure a busy street on your Mac
Stand near Saint-Sulpice. If you have a build, use `tools/picture.sh Saint-Sulpice 16 clear`
as a reference for the view. In Settings turn on **Frames per second**.
`HUD.swift` has `countPictures`, which updates the number about twice a second.
Watch for a minute. Follow [issue 13](https://github.com/Paul-HenriBJT/paname/issues/13) and send the usual and lowest readings
in the speed form with your game hour, weather, quality, version, window size and Mac details.
Leave quality unchanged. The JPEG itself cannot measure speed.

### 5. Record the Seine at night
What can you hear after 11 pm beside Pont Neuf? The [city recipe](sounds/recipes/city.json)
has a general `city.quay` recording and no `city.quay.night`. `SceneCity.swift` picks the background.
`river` and `nature` in `SoundScene.swift` handle the water itself.
Record a 20-second sample from a safe public path. Listen for wind and crackle. Leave out music and voices.
Attach a ZIP to [issue 4](https://github.com/Paul-HenriBJT/paname/issues/4) with the bank, time, weather and distance from the water.
Confirm you made the recording, give the credit and grant permission to reuse and edit it under CC0 or CC BY.
See [recordings](sounds/README.md) for longer takes. Keep sound files out of Git.

### 6. Fix a misleading language label
Settings says “Same as Mac” even when the Mac uses a language the game cannot show.
In `Settings.swift`, `Language.isFrench` checks the first language and falls back to English.
In `SettingsPage.swift`, `Row.text` supplies both labels. Look for **Game language** in Settings or in the pictures from `looks`.
Suggest short French and English wording that makes the fallback clear. Send the two lines
and a picture with the row marked. Leave language selection alone.
Adding a third language is a separate project in [issue 20](https://github.com/Paul-HenriBJT/paname/issues/20).

## Small code changes

### 7. Leave a safe gap above Back
Join [issue 17](https://github.com/Paul-HenriBJT/paname/issues/17).
**Restore defaults** sits immediately above **Back**. Their click areas touch.
At the exact boundary `SettingsPage.click` in `SettingsPage.swift` picks the first row it finds and sends Return.
A click meant to leave can reset every setting. Leave a narrow inactive band between the two rows.
In `SettingsTest.swift`, extend `settingsTest` at 950 × 740 and 900 × 560. Use `SettingsPage.scale`.
Click halfway between the two `Row.y` values. Nothing should happen. Click each label in the middle and check
it still works. Run `settings`. Leave selection, arrows and keyboard controls elsewhere alone.

### 8. Show when the volume is at its limit
`draw` in `SettingsPage.swift` draws both arrows on a selected volume row even when `handle`
cannot turn the sound any higher or lower. Hide the arrow that has no effect at 0% or 100%.
Keep the rose band and bold name. Leave both arrows at 50% and on choices that wrap around.
In `SettingsTest.swift`, extend `settingsLooks` to select **Music and radio** at the three levels.
Run `looks` and compare both sizes in French and English. Keep the values and key behaviour unchanged.

### 9. Explain the grey delivery diamond
Join [issue 16](https://github.com/Paul-HenriBJT/paname/issues/16).
In `MapDrawing.swift`, `draw` uses a white diamond for an open counter and a grey one
(`Paper.street`) for a closed counter. `legend` in `TownMap.swift` shows only the white one.
Add the grey diamond and a short label in both languages. The horizontal bar already means a closed bridge.
Run `town names`. Check the six `map_*.jpg` pictures and the small window. Open the map after 11 pm in play
to see both kinds of counter. Keep **Centre on me** clear. Leave the small rose diamonds for found views alone.

### 10. Show how close the next discovery bonus is
The pause menu's **Discoveries** page already marks found views with a small diamond.
`discover` in `TownFinds.swift` pays €25 every sixth find. In `Menus.swift`, add a short line
to `leaf` under `.finds` showing how many more views earn €25. Write it in both languages.
Run `town jobs`. In `jobs_pause_list.jpg` the first three views are found. Three more will earn the bonus.
Extend `checkFinds` in `JobsTest.swift` to check the count after six and hide the hint when no bonus remains.
Keep the order, hidden names, rewards and saved numbers intact.
To suggest a view instead, see [issue 15](https://github.com/Paul-HenriBJT/paname/issues/15).

### 11. Show how long a mission can be tried again
After a failure the top line offers J for 45 seconds. Then it goes without a word.
In `Story.swift`, `failed` sets `againT` and `objective` writes the line. Add the whole seconds left
in both languages. In `StoryTest.swift`, `storyPlay` fails once and tries again. Extend that part
and run `town story:service`. Expect 45 just after the failure and 35 ten seconds later.
J must still take the player back to the giver. Keep the 45 seconds and the missions.

### 12. Say why a crate delivery was cancelled
Taking a scooter with a crate gives the general cancellation message. In `TownJobs.swift`,
`advance` checks the vehicle, `cancel` supplies the message and `end` shows it. Mention the need for a car in both languages.
Add a scooter case to `JobsTest.swift` in `townJobs`. Run `town jobs` and check the message,
that the parcel disappears and cash stays the same. Leave the rules for letters and the payment amounts alone.

### 13. Count down a repair
The garage says “Stay here” for the whole repair. In `TownMoney.swift`, `service` counts down
and `prompt` writes the message. Show whole seconds left in both languages.
In `JobsTest.swift`, have `checkTownMoney` sample the wait in `town jobs`.
Expect 3, 2, 1 and one charge. Keep the price, three seconds and cancellation rules.

### 14. Accept pasted French accents
A baker can paste an é made of an e and a separate accent. `read` in `ShopWords.swift` rejects
the second part. Use the composed form before checking each word. Try both spellings under key `9`
in `content/shops.txt`. For each, run `zsh tools/check.sh`, rebuild and run `tools/picture.sh shop-9 14 clear`.
The two signs should match. Restore the row. Keep the length limit and rejected symbols.

## Medium code changes

### 15. Add a distance scale to the Paris map
It is hard to judge a walk after zooming. In `MapDrawing.swift`, `MapFrame.project` turns
metres into points. In `TownMap.swift`, `update` positions the map. Add a labelled scale
that changes with zoom. Run `town names`. In `NamesTest.swift`, extend `nameMaps` to check
the length against two projected points at all three scales. Keep the legend clear and leave routes alone.

### 16. Make one bus timetable
The shelter has a blank rectangle. In `TownPaths.swift`, `shelter()` makes it.
Give the near model an inset frame and printed rows based on your own street sketch.
For a close look, try `TownPaths.shelter` in place of `Craft.kiosk`
in the `kiosk_close` row of `pieces` in `Street.swift`
and run **small** `pieces kiosk_close`. Restore that row before sending.
Attach the panel to the left post. Check the sheet sits flat with no flicker.
No operator logos, new stops or changes to bus travel.

### 17. Give the fountain a softer landing
The Luxembourg jet ends in straight rods of water. In `TownGarden.swift`, `jet` builds
each arc from five bars. The near model already has drops along the arc. Taper the ends and add
a splash where each arc meets the surface. Run `town garden`. Compare `garden_basin_110.jpg`
and `garden_basin_225.jpg` with the same views before the change. Check for gaps at the water
and make sure the timing checks pass. Keep the far model, basin outline and water shader.

### 18. Give the garage sign a second clue
The plates over the garage door and the delivery doors share one outline. Only word and colour differ.
In `TownCounter.swift`, `prepare` builds the plates and bolts them to a rail. Give the garage a distinct
enamel edge that reads in grey. For example, round the corners and add a second inset border.
Run `town jobs`. Compare `jobs_garage.jpg` with the counter views. Keep the letters and bolts clear.
Leave the COURSES signs that stand out from the wall, the doors, collision and map symbols alone.

### 19. Show how much a snack helps
The café shows a price but no health gain. In `TownMoney.swift`, `prompt` shows the offer
and `buy` caps health at 100. Show the actual gain before purchase, including zero.
In `JobsTest.swift`, extend `checkTownMoney` to check all three foods at 20, 99 and 100 health.
Run `town jobs`. Both languages must fit and match what the player receives.
Keep prices, healing amounts and the need to see a quote before paying.

### 20. Show when the letter tip is at risk
The player sees a timer but cannot tell when the full tip is at risk.
In `TownJobs.swift`, `Delivery.tip` works out the bonus. In `TownMoney.swift`, `destination`
writes the address and time. Add a short, optional goal in that line for letters only.
Use words to show whether the full tip is still possible. In `JobsTest.swift`, extend
`townJobs` and run `town jobs`. Show the full tip on a clean, early trip.
Mark it as lost after a fall or when exactly a quarter of the time remains.
Keep both languages clear of other text. Leave the timer, tips, stops and saves alone.
