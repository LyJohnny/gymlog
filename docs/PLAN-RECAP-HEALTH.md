# Plan: recaps, "trust it at the gym", Apple Health (2026-12-29)

From two Fable research passes (app audit + recap design; Health / Watch / Shortcuts / sync). Nothing here is built yet
unless a line says so. Johnny's ask: weekly / monthly / yearly recaps on his real history, no lost workouts, ready to pick
up after a break, a path to sync and more users, and a real Apple strength workout starting when he starts in GymLog.

## What the audit found
Logging itself is solid: each keypad digit saves at once, a tick is on disk within 0.35 s, a killed app reopens the open
workout, failed saves show a banner. The risks sit around the app:

| # | Rank | Risk | Fix |
|---|---|---|---|
| 1 | P1 | TestFlight builds stop opening after 90 days (build 9: about 2027-03-26) | Fresh build every ~60 days, or an App Store / unlisted release |
| 2 | P1 | Everything logged after Dec 11 lives on one phone; backups sit inside the app | Switch iCloud backup on (his portal step, then `project.yml` line 5) |
| 3 | P2 | Workout left open for days: Finish stamps "now" (300 h workout), backups never run meanwhile | Finish offers "End at last set"; back up when an open workout is idle 30+ min |
| 4 | P2 | Store cannot open after an update: error screen, no in-app way back | Test first (fixture written by build 9's models); later a "restore latest backup" button |
| 5 | P2 | No versioned schema; only optional / defaulted fields migrate | Recaps store nothing; any new field optional; upgrade test before the next model change |
| 6 | P2 | Failed save during Finish still shows the summary; nothing retries by itself | Retry every 5 s, max 12, and on leaving the app; stop on success |
| 7 | P2 | Lock-screen Done with a failing save is silent (`WorkoutActivity.swift:182`) | Report through the banner path |
| 10 | P3 | After a break Profile says "No workouts yet.", streak 0 on the widget | "No workouts this week. Last: Dec 11."; hide a 0 streak |

Missing tests: A open a build-9 store with today's models; B Finish while saves fail then relaunch; C Finish a workout
whose last set is days old; D backup while an idle workout stays open; E lock-screen Done with a failing save;
F nothing deleted if the safety backup fails, `WorkoutSession.retire()`.

## Recaps
His data (measured; script and importer agree): 2026 = 113 gym days / 498 workouts / 2,146 sets / 20,112 reps /
1,333,775 lb; 2025 = 119 / 557 / 2,382 / 23,507 / 1,344,350; Nov 2026 = 6 / 24 / 100 / 984 / 71,145; week of Nov 23 =
2 / 8 / 32 / 317 / 24,625. Rules the numbers forced:
- Every workout holds one exercise, so the headline is gym days, never "workouts".
- Group by exercise, not workout name (24 names for 21 exercises). Zero-weight sets count as sets, add 0 volume.
- Assisted Pull Up weight is help, not load: left out of "biggest gains".
- Time trained caps each workout at 10 min per ticked set (five 2024 workouts were left open for hours).
- "Records" = heaviest weight or best estimated max only, first session of an exercise left out.
- Periods: Monday-first weeks, calendar months and years, phone's time zone; a workout belongs to the period it starts in.
- Empty period (his case now): one calm line and a button to the last active period. No zeros, no red, no "streak lost".

Foundation: one pure file `Packages/GymCore/Sources/GymCore/Recap.swift` (`RecapPeriod`, `PeriodSummary`, `Recap`,
`RecapStats.summary / recap / load / cappedDuration / headline`), reusing `Stats`, `ProfileStats.periodTotals`,
`HistoryWeeks`, `MuscleCoverage`. Computed on demand, nothing stored (year = about 100 ms on the Mac).

Screens: a Recap card at the top of Profile opens one screen with Week / Month / Year; arrows and swipe move between
periods. Week: gym days + 7 dots, sets, volume vs last week, time, muscle figure, records. Month: gym days + dot
calendar, volume vs last month, sets, time, top 3 exercises, body-part bars, records. Year: 6-page story (days, volume by
month, most trained, biggest gains, rhythm, summary card with Share).

## Apple Health and Watch
The watch app already records a Traditional Strength Training workout with heart rate, but only when it is open.
- Do: the phone wakes the GymLog watch app with `HKHealthStore.startWatchApp(toHandle:)` when a workout starts,
  fire-and-forget after the workout is saved (never blocks logging); one more try at the first ticked set, then stop.
- Fix on the watch: recovery after a crash (`handleActiveWorkoutRecovery`), a session delegate, Apple's end order, the real
  finish time in the snapshot (optional field) and a hard cap, so a late Finish cannot make an hours-long Health workout.
- Fallback: with no watch recording, write a plain strength workout (times only, no estimated calories) at Finish.
- Read back for recaps: average / max heart rate and active calories, kept in a local cache file, never in the store or
  backups. Denied reads look like "no data".
- Phone needs `com.apple.developer.healthkit` in `project.yml` (lead only). No Health type exists for sets / reps / weight.
- Not now: mirrored sessions (reported broken on iOS 26.0-26.1), Apple's own Workout app as recorder (duplicates).
- Trigger: tapping Start in GymLog is the trigger. Add one "Start Workout" App Intent (Shortcuts, Siri, Action button);
  he can attach it to an Arrive or "gym app opened" automation, default = open GymLog on Start, not auto-start.

## Sync and more users
Keep the local store + the existing iCloud backup (on once he enables iCloud). No CloudKit live sync now: it needs the
unique exercise name dropped and six relationships made optional (about 218 lines), and it is not a backup.
Blocking for other people, later: do not ship his bundled history, a distribution route + privacy policy, exercise
drawings are CC BY-SA "personal use" in the credits, Health data stays out of iCloud. kg units later.

## Work packages
| Pkg | Owns | Verifier |
|---|---|---|
| A foundation | `Recap.swift`, `RecapTests.swift`, `RecapRealDataTests.swift` | Numbers against the table above |
| B recap screens | `App/Features/Recap/*`, Profile entry card + break wording, widget 0 streak, `UITests/RecapTests.swift` | Screenshots |
| C safety fixes | `WorkoutSession.swift`, `BackupCenter.swift`, `WorkoutActivity.swift`, `WorkoutPause.swift`, `SaveReport.swift`, `StoreErrorView.swift`, tests A-F | Always |
| H1 watch session | `Watch/WorkoutManager.swift`, `Watch/GymLogWatchApp.swift`, `App/Health/WatchWorkoutLauncher.swift`, one call in `PhoneWatchBridge.swift` | Always |
| H2 Health on phone | `App/Health/HealthRecap*.swift`, a Settings row, matching rule in GymCore | Always |
| H3 App Intent | `App/Intents/*` | Light |
C and H touch never-land files: they stop at "ready" on their branch for Johnny's yes. Order: A + C first, B after the
mock-up is approved, H after C (both touch `WorkoutPause.swift`).

## Only a real phone + watch can confirm
The watch wakes and shows GymLog, heart rate and rings, permission sheets, one Health entry with right times, Finish out
of range, the archive signing with the phone Health entitlement, the Arrive automation locked and unlocked.

## Open decisions
1. Where recaps live and how they look (mock-up shown in chat). Default: card on Profile.
2. iCloud backup on before he trains again. Default: yes, after his portal step.
3. The 90-day TestFlight limit. Default: fresh build every 60 days through the overnight queue.
4. Who records on the watch. Default: the GymLog watch app.
