# Cue Lab 0.16

Independent offline pool trainer for Android and mobile browsers. DMX appears in the logo; the app name remains Cue Lab.

## Play

Drag the cloth to aim. Pull down the power rail and release to shoot; the percentage appears above it. Spin opens the cue-ball contact diagram and rulers. Spin resets to centre after each completed shot; ↶ restores the previous practice shot, including its spin.

TCP (Target Contact Point) lets you tap any object ball on the table, choose its pocket, check a proposed contact and apply a corrected contact. Ball in hand moves the white ball. Free practice arranges balls or starts an empty table or rack; it has no saved-layout feature.

BANK is optional in practice and 1 on 1. Its path comes from the same simulation as shot playback, at the current cue angle, power and spin. Green means the selected object banks into the selected pocket without a cue-ball foul. Amber shows the actual predicted trajectory of the first struck legal object; it does not force the path toward a pocket. Find bank searches for a successful shot. Pull to the indicated power to reproduce it. Guides have rounded ends and thicker contact rings; illegal first contact is red and has no object-potting extension. Cue finish markers also work in matches and are deliberately smaller than a ball. Full-table object guides extend farther. The optional light bank ruler shows the mirror-pocket, equal-angle construction; the midpoint shortcut only applies when both ends are equally far from the cushion. It is a geometric lesson, separate from the simulated bank path.

Play 1 on 1 offers Beginner, Intermediate and Professional, with random opponent names and avatars. The local player can choose a name, avatar or cropped device photo. Each turn has a 30-second clock in the top bar, visible above the smaller translucent spin panel. Leave match returns to the game menu. Internal clean-aim probabilities are 0.4, 0.6 and 0.9; these are not win-rate promises. Professional searches more candidates and chooses among comparably good target balls and routes. Pool racks and break choices vary. Human and opponent breaks alternate across new matches. White can be dragged behind the head string on a pool break; snooker placement is inside the D. After placement, drag the cloth to aim.

The game menu offers 8-ball, 9-ball and 15-red snooker. Pool includes legal first contact and cushion-after-contact when no ball is potted, four-object-ball cushion requirements on an unpotted break, group clearance before the 8, early-8 loss and break-8 respotting. Nine-ball adds lowest-first contact, combination wins on the 9, push out and three consecutive fouls. Snooker implements red/colour alternation, colour nomination, 4–7 point fouls, colour respotting, ordered clearance, D placement, free-ball selection, play-again/replacement choices, visible-ball miss warnings, playing away from touching balls on, simultaneous-first-contact penalties, free-ball value/covering exceptions and tied-black respotting. In-app rules are under Settings & learn.

Rules references: [WPA pool rules](https://www.wpapool.com/wp-content/uploads/2026/01/2026.01.02-WPA-Rules.pdf), [WPBSA snooker rules](https://wpbsa.com/wp-content/uploads/2198_WPBSA-Rulebook-2024-25.pdf). This is an offline adaptation, not a tournament referee: snooker miss/best-effort judgments are automated; push-stroke, jump, conduct and stalemate adjudication are not comprehensively modelled. Pool uses automatic pots rather than called-shot declarations and does not offer every tournament re-rack option. Do not describe it as complete tournament-rule parity.

Free practice allows direct white- and object-ball dragging. Ball tray adds available balls with a tap; Clear table removes the object balls. Fifteen-red snooker is available in practice. Arrangement controls occupy a separate row, leaving the bottom cushion reachable. Full and Medium display sizes are available; snooker always uses Full. Medium 8-ball collects potted groups on opposite sides; 9-ball uses a single collection side.

Learn / ⚙ includes teal, grass green, dark-green baize and blue cloth, plus two offline videos. Position for the next ball demonstrates follow, draw, English and bank shots with two object balls and both pots. Controls & game modes covers TCP, repeat, Free practice, settings and 1 on 1. Each video shows one table, uses paced male narration, and can be closed with ×. The 0.15 recordings cover the bank ruler, profile, table sizes, timer, leave-match control, snooker and 9-ball as well as the shot lessons.


## 0.16 changes (summary)

- Practice racks (8-ball, 9-ball, snooker) run the same referee as 1 on 1 in solo mode: legal targets, fouls, colour nomination and respotting apply; the table always returns to the player; ↶ also restores the referee state. Clear table has no rules.
- Layout: no footer; one status pill in the header (nothing covers the table or pockets); rule actions (Nominate, Push out, Plan bank) appear only when relevant; sound toggle moved to Settings; Play is the primary button.
- Spin panel: compact, thin rulers, docks once where it hides the least of the shot and never moves while being edited.
- Sounds: cushion hits below 40 cm/s and ball touches below 6 cm/s are silent; louder and brighter with impact speed.
- Break: contacts resolve in time order and a struck object ball packed against others uses restitution 0.5, so a full break spreads the rack (~0.8 balls left within 10 cm of their rack spot, ~1.4 potted per break over 27 test breaks).
- Pockets: rounded cushion noses curve into each pocket and the straight cushion ends 0.3R (corners) / 0.2R (sides) early, so balls meeting the rail just short of a pocket are steered in (55/60 in the near-pocket test, up from 34); hole size unchanged. Jaw restitution 0.3.
- Snooker messages always state whose turn it is. Solo practice never awards a free ball after your own foul.
- Tutorials: a 50-second spin video (top, draw, English with the spin panel) and the controls video; narration is play/guide content only, Kokoro bm_lewis voice at natural pace.
- TCP “Show correction” marks the contact that pots under the physics; “Aim here” aims exactly at the chosen contact. (Previously: refines the geometric aim (±1.5°) so the shot pots under the physics, including throw.

## Build and verify

From the workspace root:

```sh
npm test --prefix cue-lab
python3 cue-lab/android/build.py
```

The signed APK is `releases/Cue-Lab-0.16.0.apk`. The build uses workspace Android tools and the existing private signing key; do not distribute signing material. APKs install on Android, not iPhone. No native iOS package has been built.

Browser preview:

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory cue-lab/dist
```

Current browser QA scripts use Chrome DevTools on port 9226 and the preview on 8765. `release-check.mjs` checks break placement, snooker sizing, direct dragging and bank aiming. `check-guides.mjs` verifies the actual/low-power bank route and illegal-contact guide; its deterministic match fixture is injected only into the test browser response. No test hook is shipped. `verify-release.mjs` checks exits, preferences and embedded video playback/seeking. `check-tutorials.py` decodes both complete videos and checks chapter pacing and recorded two-pot outcomes.

Tutorial sources are in `qa/record-tutorials.mjs`, `qa/render-tutorials.py`. Recording uses real browser gestures. Render tools are under workspace `tools/cuelab-media` and `tools/cuelab-voice`. John male Piper voice uses LibriVox source recordings; model: https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US/john/medium . Regenerate captures before rendering if raw frames have been cleaned.

## Model and asset notes

The pool table is 224 × 112 cm and snooker 356.9 × 177.8 cm. Ball radii match 8 Ball Pool's on-screen proportion (pool 3.35 cm, snooker 2.95 cm). Corner pockets open 1.7 ball diameters and sides 1.6 (snooker 1.6/1.5); a ball drops when its centre passes the slate edge, then rattles in the hole for ~0.5 s before sinking. Physics runs at 240 Hz with adaptive sub-steps (no ball moves more than 0.6 R per sub-step) and exact time-of-impact ball contacts, so cut angles are exact at any speed. Balls slide then roll (kinetic friction couples velocity and spin, Δu = −2.5 Δv), so stun, draw, follow and the rolling-ball "30° rule" emerge naturally. Ball–ball restitution is 0.92. Ball–ball friction adds small cut- and spin-induced throw (scaled to about a third of real values so the guide stays trustworthy; the guide line uses the simulated direction). Cushions lose more energy at speed and couple english through nose friction. Power is progressive (about 9.5 m/s at 100%). Orientation is a quaternion per ball.

Balls are ray-traced per pixel at device resolution (stripe band, number discs, spotted cue ball, overhead-lamp lighting). Ball, cue-tip, cushion, clock-tick and turn-chime sounds are synthesised in `sound.mjs` (no third-party audio). The 30-second clock ticks from 10 s on the human turn and pauses while the app is in the background; the human turn is announced with a chime and vibration (Android bridge `CueLabNative.vibrate`). Free practice can shoot while arranging; there is no Play-layout step.

Tutorial videos are re-recorded for each release with `qa/record-tutorials.mjs` and rendered with `qa/render-tutorials.py`; lessons are regenerated with `qa/find-position-lessons.mjs` first.

The personal comparison build retains a pocket sound extracted from the user-provided installed game. That sample is not cleared for public distribution: delete `dist/audio/pocket.mp3` before publishing and the synthesised pocket drop is used automatically. Research captures under `qa/reference` are comparison evidence, not app assets.
