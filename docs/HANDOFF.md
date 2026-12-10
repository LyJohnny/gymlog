# GymLog handoff (2026-12-10)

## Done (all checked in the iPhone 17 Pro simulator, nothing on a real device yet)

- Imports the Strong export on first launch: 1,349 workouts, 5,802 sets, 21 templates rebuilt from history.
- Start Workout, active workout sheet with set table and custom keypad, rest timer (absolute end time, survives relaunch), finish summary, History with day headers, Calendar, Exercises (used first), Profile, Measure.
- Widgets, rest-timer Live Activity with Skip/Done, watch app with phone bridge.
- Template saving: finished sets are written back to the template by stable id (`TemplateMerge`). Four verifier rounds; see `VERIFIER_FINDINGS.md` (three P3s accepted, listed under Round 4).
- Exercise pictures and how-tos: `data/exercise-media/` (73 of 158 exercises have line drawings, 65 text only, 20 nothing). About tab with tap-to-flip drawing, steps, muscles; thumbnails in lists, picker and template preview; "?" / How To from the workout; your own photo per exercise; a "Machine settings" note per exercise shown under the title in a workout; Credits in Settings.
- Rebuild or check the media bundle: `python3 -I tools/exercise-media/build_media.py build` / `check`. Mapping is `tools/exercise-media/mapping.json`.

## Not verified (needs a real iPhone / watch)

- Notification banner and sound at end of rest, Live Activity on the real lock screen, widgets on the home screen.
- Watch: Digital Crown, haptics, heart rate, HealthKit save, commands queued while the phone is away.
- Store upgrade on a device, the "Finish It and Start New" template prompt.

## Known rough edges

- Renaming a built-in exercise loses its drawings (lookup is by exact name).
- "Delete all data" leaves exercise photo files in the App Group folder.
- `-gymlogScreen settings` debug shortcut does not open Settings.
- Lat Pulldown drawing shows a V-bar grip; "Triceps Extension" (no suffix) how-to assumes an overhead rope extension, unconfirmed.
- No drawing: Shoulder Press (Machine), Lateral Raise (Cable), Face Pull, Wrist Roller, Triceps Extension, Pull Up (Assisted). Add your own photo.
- Watch saves the HealthKit workout; the phone must not also save one.

## Installing on the iPhone (needs Johnny)

1. Open `GymLog.xcodeproj` (run `xcodegen generate` first), pick your team under Signing for the three targets (GymLog, GymLogWidgets, GymLogWatch), or give the team id so it can go in `project.yml` as `DEVELOPMENT_TEAM`.
2. The app uses an App Group, HealthKit (watch) and Time Sensitive notifications. A free Apple account signs for 7 days at a time and may refuse some of these; a paid account ($99/yr) does not expire weekly.
3. Plug in the phone, select it, Run.

## Open decisions

- App name ("GymLog" is a working name).
- Free or paid Apple developer account.
- Later: machine/gym tag with separate history, muscle diagram, gym check-in email, iCloud sync.
