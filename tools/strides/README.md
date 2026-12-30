# 100STYLE to Bip01

The recordings are 100STYLE by Ian Mason, Sebastian Starke and Taku Komura (2022), https://zenodo.org/record/8127870, licence CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). They were changed: cut, straightened, closed into loops, resampled and fitted to other bodies. `movement/CREDITS.txt` says so in the app, and must go wherever the pack goes.

Run from the game directory. The argument is the folder containing both CSVs and the style folders. The tool reads the two skeletons from `scans/scans.pack`.

```sh
tools/strides/strides.sh /path/to/100STYLE --check --pictures
```

The default writes `movement/strides.pack` and `movement/CREDITS.txt`. Missing styles, files and unusable cuts are printed. Malformed input stops conversion. `--check` reads back the encoded samples and exits nonzero on failed checks, leaving the result available for inspection. `--pictures` writes `.out/strips/<name>.png`. Each pair shows the recording in grey and the fit in colour, blue left and orange right. Side view above, front below. `--odd` runs only Kick and Cat, including runs and sideways and backward motion, with output under `.out/odd`.

## Playback

[Clip list and check results](Clips.md) for the full set.

The game keeps one: `Strides.shared`, from the packed app or, when run from the project folder, from `movement/`; `PANAME_STRIDES=off` or a path changes that. `Gait` picks the walks of each person (`Manner.takes`), the walks that go with busy hands (`Stand.grip`), and the starts, stops and turns, which are looked up with `still: true`: the way and the heading are taken out, the game moves and turns the person. The backs are set upright by the same angles in every take (`Strides.raise`). Backward and side steps are in the pack but not used yet. Look up `clip(name, mirrored: flip)` and `info[name]`. Names use the dataset spelling, e.g. `PigeonToed_walk` for f08 and `m_PigeonToed_walk` for m08. A missing file, missing clip or disallowed mirror returns nil. Use the existing movements as fallback.

* For locomotion pass the **accumulated** stride count to `info.time(phase, mirrored: flip)`. It returns seconds for `Rig.stride`. Do not wrap at 1. Phase 0 is the left heel, 0.5 the right, 1 the next left. The mirrored clock begins at the first recorded right heel. Swap the two foot and hand lists when mirroring. Hands are ordered left, right.
* Each `Footfall` pairs heel-down with toe-off in seconds. A trailing toe can exceed the duration. Inspect the preceding lap too when testing support. For stride length use `length(clip.travel) / Float(info.left.count)` or the current heel interval and displacement. `info.speed` assumes a 0.90 m leg. `Clip.speed` uses the fitted rig. All travel is +z, including backward and side takes, so the body can face away from +z.
* Play idle loops and nonlooping start, stop and turn takes by elapsed seconds. Their contacts may be clipped at the ends. `foot` gives the first foot to lift on a start or the last to land on a stop. `turnDegrees` is unwrapped pelvis yaw, positive left and negative right. Swap the side and negate the angle when mirroring. Turn speed is net ground displacement divided by duration, so it can be small on a U-turn. `first` and `last` identify source frame indices in the named BVH, counting from zero.
* Forward locomotion uses `walk`, `jog` and `run`. Side and backward takes keep the `side_` or `back_` prefix. Walks cover 0.35–2.2 m/s. Run takes under 2 m/s become jogs, checked at 1–2.6 m/s. Runs are checked at 2–6 m/s. There is no speed scaling to meet these ranges.

## Cuts

The search tests both 30 Hz grids of each 60 Hz recording and two to eight alternating strides. The log gives the longest straight window and fastest path before loop matching. Windows overlap. Grid 1 starts one source frame later. A mixed take can supply forward running with flight, or a missing walk with double support. The two halves must have comparable speeds. Starts and stops require double support at the slow end and forward motion at the other. Turns need steps and at least 90° of unwrapped yaw.

Opposite step phases cancel much of the hip sway. Three averaged hip positions estimate the bend radius. A straight stretch has at least 12 m radius, at most 8° of heading change and less than 9 cm of residual lateral deviation. The mean angle from the ankle midpoint to the head must be within 3° of vertical. A consistent bank across straight forward walks sets the style offset. The fastest clean straight cuts rank first. A fallback removes the mean bank around the ground line and the constant turn before fitting the feet. Neither correction may exceed 8°. The fitted path must pass the straight tests too.

## Checks

Support comes from the height and velocity of heel and forefoot at 30 Hz. A loop can close between any two keys. The log gives the offset to the first left heel in keys and the overlap width on each side. Playback starts at that heel. The checks compare decoded world axes with the aligned take before blending, after spine mapping, excluding solved joints. The limit is 4° outside the overlap and 8° inside. The two keys at the join and playback phase zero must change angular velocity by less than 1.5° per frame or no more than the same bone elsewhere outside the overlap.

The converter tries cuts in score order on both rigs and checks the final pack again with `--check`. Foot tests use heel, ball and toe pivots at keys and halfway between with cubic rotations. They measure motion of the same sole point during contact, allowing heel and toe roll. Contact times have one frame of tolerance. The wrist line reports mean left and right distances and signed depth relative to the pelvis. These are skeleton checks. They cannot test skinned shoes, props, terrain or blending in the game.
