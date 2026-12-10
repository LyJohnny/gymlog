# GymLog handoff (2026-12-10)

## Done (all checked in the iPhone 17 Pro simulator, nothing on a real device yet)

- Imports the Strong export on first launch: 1,349 workouts, 5,802 sets, 21 templates rebuilt from history.
- Start Workout, active workout sheet with set table and custom keypad, rest timer (absolute end time, survives relaunch), finish summary, History with day headers, Calendar, Exercises (used first), Profile, Measure.
- Widgets, rest-timer Live Activity with Skip/Done, watch app with phone bridge.
- Template saving: finished sets are written back to the template by stable id (`TemplateMerge`). Four verifier rounds; see `VERIFIER_FINDINGS.md` (three P3s accepted, listed under Round 4).
- Exercise pictures and how-tos: `data/exercise-media/` (8 MB). Every one of the 158 built-in exercises has at least 3 steps, a primary muscle and a picture of some kind: 72 exact everkinetic drawings, 14 exact wger.de pictures, 44 "Similar" drawings of the same movement (captioned "Similar: ..." under the picture), 28 muscle diagram only. Every About tab has a front/back muscle diagram (primary bright blue, secondary lighter); exercises with no picture use a small diagram as their list thumbnail. About tab with tap-to-flip drawing, steps, muscles; thumbnails in lists, picker and template preview; "?" / How To from the workout; your own photo per exercise; a "Machine settings" note per exercise shown under the title in a workout; Credits in Settings.
- Rebuild or check the media bundle: `python3 -I tools/exercise-media/build_media.py build` / `check` (check fails on fewer than 3 steps, no primary muscle, a muscle name the diagram can't draw, or a missing "Similar" caption). Picture tiers are set in `tools/exercise-media/mapping.json`; hand-written steps (24 exercises, incl. Triceps Extension as an overhead rope extension) in `tools/exercise-media/authored.json`. Muscle diagram outlines are vendored from MuscleMap (MIT) in `Vendor/MuscleMap/`.
- Media lookup uses a stable `libraryKey` (original built-in name, backfilled at launch), so renaming a built-in keeps its pictures. Deleting an exercise or "Delete all data" also deletes the photo files.
- "Graphite blue" restyle (2026-12-10): deeper black, brighter blue, each exercise in its own card, completed set rows turn green; same layout and controls. Tokens in `docs/SPEC.md`; before/after shots `docs/reference/shots/style-*`.

- Body-part grouping (2026-12-10): Start templates under collapsible body-part headers (his 21: Legs 7, Chest 2, Back 3, Shoulders 4, Arms 5; group = first exercise) and Exercises in body-part sections with jump chips; "Recent" / "Used First" switches bring back the old lists. Shots `docs/reference/shots/group-*`.

## Not verified (needs a real iPhone / watch)

- Notification banner and sound at end of rest, Live Activity on the real lock screen, widgets on the home screen.
- Watch: Digital Crown, haptics, heart rate, HealthKit save, commands queued while the phone is away.
- Store upgrade on a device, the "Finish It and Start New" template prompt.

## Known rough edges

- No exact picture exists (CC BY-SA / CC0 only) for: Lat Pulldown wide bar and Lateral Raise (Cable) and Pull Up (Assisted) (shown as "Similar"), Face Pull and Wrist Roller (muscle diagram only). Add your own photo for these.
- Several older everkinetic drawings are cropped close-ups in one of their two frames (e.g. Deadlift (Dumbbell), Romanian Deadlift, Squat (Barbell), Chest Dip).
- Watch saves the HealthKit workout; the phone must not also save one.

## Installing on the iPhone (on hold until Johnny says go)

Paid developer account; team is set in `project.yml` (`DEVELOPMENT_TEAM`) and Xcode is signed in. Not done yet, on Johnny's instruction (2026-12-10): no device build, nothing registered on the developer account.

When he says go: phone plugged in, unlocked, trusted, Developer Mode on (also on the watch). The first device build registers three app ids, the App Group and the phone on his account; then install on phone and watch and check the "Not verified" list above.

## Open decisions

- App name ("GymLog" is a working name).
- Later: machine/gym tag with separate history, gym check-in email, iCloud sync.
