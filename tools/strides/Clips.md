# Street clips

Use `Style_kind` for f08 and `m_Style_kind` for m08. A dash means use a fallback. All speeds are `StrideInfo.speed` in m/s at a 0.90 m leg. Read `duration`, `mirror`, `left` and `right` from the pack. Keep the phase clock running through all strides.

## Forward motion and transitions

Start shows the first foot off. Stop shows the last foot down. Turn gives net displacement per second, then side and unwrapped pelvis angle. L means the actor’s left. R means right. Swap sides when mirroring. An idle cell of 0.000 means a standing loop is available. The last column describes the cues used to distinguish the transitions.

| Style | walk | jog | run | idle | start | stop | turn | Style cue |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Neutral | 0.957 | 1.885 | — | 0.000 | 0.858 R | 0.498 L | 0.431 R160.7° | Ordinary gait, both shoes planted at rest |
| HandsInPockets | 1.044 | — | — | 0.000 | 1.185 R | 1.435 R | 0.360 L169.3° | Both wrists stay near the hips |
| ArmsBehindBack | 0.973 | — | — | 0.000 | 0.674 L | 0.565 R | 0.197 R179.4° | Wrists paired behind the pelvis |
| ArmsFolded | 0.897 | — | — | 0.000 | 1.385 R | 0.542 R | 0.234 L177.3° | Wrists cross high in front |
| OnPhoneLeft | 1.006 | — | — | 0.000 | 0.562 L | 0.609 R | 0.372 L174.6° | Left wrist held by the head |
| OnPhoneRight | 1.015 | — | — | 0.000 | 0.798 L | 0.543 R | 0.441 L168.9° | Right wrist held by the head |
| Old | 0.715 | — | — | 0.000 | 0.460 R | 0.503 L | 0.458 R91.2° | Rounded back, short shuffling steps |
| WalkingStickLeft | 0.915 | — | — | 0.000 | 1.325 R | 0.768 L | 0.306 R150.4° | Left wrist forward for a cane |
| WalkingStickRight | 0.906 | — | — | 0.000 | 0.659 R | 1.340 R | 0.340 R153.5° | Right wrist forward for a cane |
| Heavyset | 1.025 | 1.603 | — | 0.000 | 1.305 R | 0.594 L | 0.568 R179.4° | Wide, bent arms |
| Proud | 1.202 | 1.541 | — | 0.000 | 1.310 R | 1.287 L | 0.166 R168.6° | Upright chest, marching arm swing |
| Rushed | 1.892 | — | — | 0.000 | — | 1.270 L | 0.169 R182.6° | Strong arm drive and quick steps |
| Elated | 1.292 | 1.902 | — | 0.000 | 1.006 R | 1.092 L | 0.457 R166.4° | Large upward arm swings and bounce |
| Depressed | 0.688 | — | — | 0.000 | 1.206 L | 1.207 L | 0.523 R158.1° | Gaze down, neck bent |
| CrowdAvoidance | 0.638 | — | — | 0.000 | — | — | 0.687 R127.1° | Arms drawn in, evasive turn |
| Followed | 1.448 | — | 2.088 | 0.000 | — | 1.545 R | 0.939 L155.3° | Looks over the shoulder |
| LimpLeft | 0.725 | — | — | 0.000 | 0.856 R | 0.995 R | 0.563 R172.6° | Less flexion in the left knee |
| LimpRight | 0.770 | — | — | 0.000 | 0.595 L | 0.547 L | 0.292 L151.7° | Less flexion in the right knee |
| Strutting | 0.791 | 1.557 | — | 0.000 | 0.687 R | 1.088 R | 0.552 R147.8° | Chin up and swinging shoulders |
| WiggleHips | 0.524 | — | — | 0.000 | — | — | 0.602 R177.8° | Raised wrists, swinging hips |
| SwingShoulders | 0.916 | — | — | 0.000 | 0.670 R | 1.187 R | 0.020 R156.8° | Large chest twist relative to pelvis |
| PigeonToed | 0.462 | — | — | 0.000 | 0.938 L | 0.328 R | 0.605 L163.0° | Toes point in |
| DuckFoot | 0.620 | — | — | 0.000 | 0.677 L | 0.415 R | 0.274 L166.4° | Toes point out |
| LookUp | 0.745 | — | — | 0.000 | 0.625 R | 0.630 R | 0.209 L181.5° | Chin raised, nearly level during the turn |
| BentForward | 1.094 | — | — | 0.000 | 1.418 L | 1.022 R | 0.352 L176.6° | Deep bend at the waist |
| Drunk | 0.962 | — | — | 0.000 | — | 0.980 L | 0.705 R162.1° | Unsteady trunk, arms out for balance |
| Angry | 1.564 | — | — | 0.000 | 1.143 R | 1.038 R | 0.340 R175.0° | Bent head and forceful forearms |
| ArmsBySide | 1.019 | — | — | 0.000 | 0.753 R | 0.918 L | 0.324 L179.0° | Small, low arm swing |
| LeanBack | 0.692 | — | — | 0.000 | — | — | 0.117 R146.1° | Trunk held behind the hips |
| Monk | 0.665 | — | — | 0.000 | 1.004 R | 1.033 L | 0.169 R152.7° | Bowed head, wrists together in front |
| Skip | — | — | — | 0.000 | 0.713 R | — | 0.534 R171.2° | High knees and bounce |
| BigSteps | — | — | — | 0.000 | — | 1.018 R | 0.511 L177.1° | Long reaching steps |
| Akimbo | — | — | — | 0.000 | 0.495 L | 0.547 R | 0.231 L169.5° | Elbows out, hands at the waist |

## Other directions

| Style | back_walk | back_jog | side_walk | side_jog |
|---|---:|---:|---:|---:|
| Neutral | 0.814 | 1.027 | 0.572 | 1.334 |
| CrowdAvoidance | 0.440 | 1.039 | 0.406 | — |

## Selection notes

* Old’s forward file peaked at 0.282 m/s. The mixed take supplies a rapid shuffle with double support. The Old run stayed below 1 m/s. Followed and Elated also use straight stretches from mixed takes.
* Rushed and Angry runs and the CrowdAvoidance side run lacked a clean loop on a straight path. The fast Angry transition accelerated too much to repeat. Skip’s alternation and curve tests left no straight two-stride loop. BigSteps had no clean fit on both rigs.
* StartStop’s single shuffles add no distinct style. The other missing transitions lacked a clean planted pause, straight forward motion or the defining gesture. The selected Followed turn looks back, and Proud swings its arms through the turn.
* Drunk’s idle omits the actual step and retains the sway. Skip and BigSteps have understated, near-neutral idles. WalkingStick and OnPhone clips need props. BentForward and LeanBack are exaggerated poses. Check these on the clothed models before using them for ordinary street traffic.

## Full-set checks

164 motions on two skeletons, 6,421,152 bytes. The table gives the worst value over the applicable clips.

| Check | Clips | Worst | Limit |
|---|---:|---:|---:|
| Standing shoe slide | 328 | 0.9831 cm | 1 cm |
| Ground / scaled rig ground | 328 | 0.8181 / 0.9070 cm | 1 cm |
| Direction outside the join | 328 | 2.2291° | 4° |
| Direction in the overlap | 152 | 7.9592° | 8° |
| Mean sideways lean | 196 | 2.9930° | 3° |
| Bend / smallest fitted radius | 196 | 7.9735° / 12.5 m | 8° / at least 12 m |
| Endpoint rotation difference | 152 | 0° | 1.5° |
| Angular velocity change | 152 | 18.1273°/frame | Under 1.5 or within that bone’s range outside the overlap |
| Heel / toe timing | 86 | 1 / 1 frame | 1 frame |
| Wrist / clasp error | 88 / 30 | 3.9727 / 1.0742 cm | 4 / 2 cm |
| Reversed knees, elbows or sides | 328 | 0 | 0 |
| Double mirror / joint reflection | 328 | 0° / 0.0002 cm | 0.01° / 0.1 cm |

The ankle at the source join of `m_Rushed_walk` changes by 18.13°/frame against 19.42 elsewhere. At playback phase zero the largest change is 16.98 on the calf of `m_Old_walk` against 17.07 elsewhere. These quick movements warrant a look in playback.

The numerical review covered both rigs. Pocket wrists averaged 19–23 cm from the pelvis on f08, phone wrists 17–20 cm from the head and behind-back wrists 13–19 cm apart, 14–19 cm behind the hips. Drunk’s idle has 20 cm of hip sway with 0.023 cm of measured foot slide. The 33 turns span 91–183°. The slow end of each start and stop has both feet down and at most 0.207 m/s of hip motion over the first or last three frames.
