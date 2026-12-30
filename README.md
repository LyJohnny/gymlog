# GymLog

A native iPhone and Apple Watch workout logger I built to replace a paid workout tracker I was subscribed to, for my own daily use.

<p>
  <img src="docs/reference/shots/sweep1fix-C-after-pro-resting-1.png" width="200" alt="Workout in progress: one set ticked green, rest timer counting down with Skip, Reset and plus/minus controls">
  <img src="docs/reference/shots/sweep1fix-A-after-lock-resting.png" width="200" alt="Lock screen Live Activity with the rest countdown, the next set and Skip and Done buttons">
  <img src="docs/reference/shots/sweep2fix-D2-after-history.png" width="200" alt="History list with day headers, a muscle diagram for each day and workout cards showing volume and best set">
  <img src="docs/reference/shots/refine2-C-after-exercise-about.png" width="200" alt="Exercise About tab with a line drawing of the chest press, a Watch Video button and how-to steps">
  <img src="docs/reference/shots/recap1-year-1.png" width="200" alt="Year recap: 113 gym days, compared with last year, and a dot for every day of the year">
  <img src="docs/reference/shots/sweep1fix-B-after-set-46.png" width="200" alt="Apple Watch app showing the current set, weight and reps, heart rate and a Done button">
</p>

It is a personal app. It is not on the App Store; I install it on my own phone through TestFlight.

## Features

**Logging**
- Templates on the Start screen, grouped by body part; one tap starts a workout.
- Set table with previous values, a custom number keypad, warm-up / drop / failure sets, and pause and resume.
- Finishing updates the template with the weights and reps you actually did, without dropping sets you skipped.

**Rest timer and Live Activity**
- A rest timer starts when a set is ticked, with a notification when it ends.
- Lock screen Live Activity and Dynamic Island countdown, with Skip and Done buttons that work without opening the app.

**Apple Watch**
- Start a template, log sets, and see the rest timer and heart rate from the watch.
- Starting a workout on the phone starts a strength workout on the watch and saves it to Apple Health.

**Widgets and Shortcuts**
- Home and lock screen widgets: this week, last workout, and a calendar.
- A "Start Workout" shortcut.

**History, stats and records**
- History as a list, a calendar or weeks, with search and filters, and a front/back muscle diagram for each day.
- Per-exercise history, charts and records (estimated one-rep max, best sets).
- Profile stats, body measurements, and week, month and year recaps.

**Exercise library**
- 158 built-in exercises, each with how-to steps, target muscles and a drawing or muscle diagram. You can add your own photo and a note for machine settings.

**Data**
- Imports a Strong CSV export. My full history (about 1,350 workouts) is bundled and imported on first launch.
- Exports to the same CSV format.
- Automatic full backups after each workout, with restore from Settings.

## How it's built

- SwiftUI and SwiftData, iOS 26 and watchOS 26, Swift 5 language mode.
- The Xcode project is generated from `project.yml` with XcodeGen.
- `Packages/GymCore` is a Swift package with all the non-UI logic: models, the CSV importer and exporter, stats and records, the rest timer, backups and watch sync. It is tested on its own with `swift test`.
- Three targets: the iPhone app, a widget extension (widgets and the Live Activity) and the watch app.

A few decisions worth knowing about:
- **The rest timer is an end time, not a counter.** It is stored as an absolute `Date`, so it stays right when the app is in the background or killed.
- **Import is idempotent.** Importing the same CSV twice adds nothing. Workouts are matched by their sets and start time, allowing for time zone shifts. Values outside sane ranges are stored as empty at import.
- **One shared store.** The SwiftData store lives in an App Group container so the widgets and lock screen buttons can read it. If the App Group is missing, the app shows an error instead of quietly opening an empty store.
- **Backups are readable without the app.** A backup is one file: a text header, a one-line JSON manifest, then the data as compressed JSON. It goes through the model layer rather than copying the database, so it can be restored into a newer version of the store.

## Testing

- **GymCore unit tests:** 330 tests in 48 suites (Swift Testing), all passing when I ran `swift test --package-path Packages/GymCore` on 2026-12-30. They cover the importer against the real export, stats, template updates, backups, watch sync and rest timer logic.
- **UI tests:** 176 XCUITest cases in `UITests/` (counted from the source), run in the iPhone simulator against a fixed test store.

## Project layout

```
App/        iPhone app (SwiftUI screens, workout session, backups, Health, Shortcuts)
Watch/      Apple Watch app
Widgets/    Widgets and the rest timer Live Activity
Packages/   GymCore: models and all non-UI logic, with unit tests
UITests/    UI tests run in the iOS simulator
Vendor/     MuscleMap body outlines for the muscle diagrams
data/       Bundled workout history CSV and exercise drawings and steps
tools/      Script that builds and checks the exercise media bundle
scripts/    TestFlight upload script
docs/       Spec, plans, handoff notes, verifier findings and screenshots
```

## Build and run

The Xcode project is generated and not checked in. You need Xcode with the iOS 26 SDK and XcodeGen. Run from the repo root:

```sh
xcodegen generate
```

```sh
swift test --package-path Packages/GymCore
```

```sh
xcodebuild -project GymLog.xcodeproj -scheme GymLog -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build build
```

## How it was made

I built GymLog with Claude Code as a coding agent, directed and reviewed by me. I wrote the spec and made the design calls; the agent wrote most of the code. Each change went through unit and UI tests, simulator screenshots and a separate verifier pass that tried to break it before it landed. The specs, plans, handoff notes and verifier findings are in [`docs/`](docs/), and the agent instructions are in [`CLAUDE.md`](CLAUDE.md).

## Credits

- Exercise drawings and how-to steps come from openly licensed sources; see [`data/exercise-media/CREDITS.md`](data/exercise-media/CREDITS.md).
- Muscle diagram outlines are from MuscleMap, MIT licensed; see [`Vendor/MuscleMap/LICENSE`](Vendor/MuscleMap/LICENSE).
