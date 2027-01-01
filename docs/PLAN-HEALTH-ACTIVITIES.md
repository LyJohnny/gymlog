# Plan: Apple Health workouts in GymLog (Fable, 2026-12-31)

Johnny records his gym session on the watch with Apple's Workout app (Strength Training) and wants that time and
heart rate in GymLog. He also wants other activities (cycling, badminton, basketball) to show up, and a first-launch
offer to bring in Apple Health data. Status: plan only, nothing built. Mock-up shown in chat.

## What exists today

- The phone asks Health for permission to **save** workouts only (`App/Health/PhoneHealth.swift:58`, `read: []`).
- GymLog's own watch app records a strength workout with heart rate when the phone wakes it
  (`WatchWorkoutLauncher.swift`, `Watch/WorkoutManager.swift`). Each is tagged with the GymLog workout's id
  (`HKMetadataKeyExternalUUID`).
- `Info.plist` already has the read wording ("reads your workouts and heart rate…"), and the HealthKit entitlement is on.
- Johnny logs one exercise per GymLog workout, so a gym visit is a **gym day** with about 5 workouts
  (`Stats.GymDay`), not one workout.

## Two findings that shape the design

1. **The watch runs one workout recording at a time.** If GymLog wakes its own watch app while Apple's Workout app is
   recording, watchOS ends the first one. "Record on Apple Watch" in Settings does exactly that today. So the plan
   needs one explicit choice of who records: Apple's Workout app, GymLog, or none.
2. **Health data must stay out of iCloud backups.** App Review rule 5.1.3 forbids storing personal health information in
   iCloud, and the earlier plan (`PLAN-RECAP-HEALTH.md`) already said the same. So Health workouts are **not copied
   into the store**. GymLog reads them from Health and keeps a local cache file that is excluded from backups. On a
   new phone they come back from Health itself. This also means no change to how workouts are stored.

So "import from Apple Health" means **connect once**: after the permission sheet, the whole Health workout history
shows up in GymLog. Nothing is duplicated, and deleting a workout in Health removes it here too.

## How it works

### Reading (phone only)

- Permission: one request for reading workouts, heart rate, active energy, and cycling and walking/running distance,
  on top of the existing save permission. Asked only from a button (welcome step, a one-time card in History,
  Settings). Never out of the blue.
- iOS never says whether reading was refused. After connecting, an empty result shows: "Nothing from Apple Health yet.
  If you expected workouts, allow GymLog in the Health app: your picture > Apps > GymLog."
- Fetch with an anchored query (first run loads everything, later runs only changes and deletions), on
  `PhoneHealth`'s own queue like every other Health call. Refresh when the app becomes active and after Finish.
  No background delivery in version 1 (it needs an extra entitlement).
- Per workout we keep: Health id, activity type, start, end, duration, average and peak heart rate, active calories,
  distance, the app that recorded it, the GymLog workout id if tagged, and the time zone. Heart rate and calories
  come from the workout's own statistics; where missing, a statistics query over that workout.
- Cache: `Application Support/HealthCache/activities.json` plus the query anchor, marked excluded from backup.

### Matching rule (pure logic in GymCore, fully tested)

Input: Health workouts and GymLog gym visits (a day's workouts, first start to last end).

1. **Recorded by GymLog's watch app** (tagged with a workout id, or from our bundle id): belongs to that workout.
   Never shown as its own card.
2. **Gym-type workout** (traditional or functional strength, core, cross training, HIIT, mixed cardio, "other") that
   **overlaps a gym visit** (15 minutes of slack either side): linked to that visit. Its duration becomes the
   visit's "time at the gym"; heart rate and calories go on the day line.
3. **Everything else** (cycling, running, sports, or a gym-type workout with no GymLog sets that day): a standalone
   activity.
4. Two recordings of the same visit (GymLog's and Apple's): use one, the longer, and never count both.

### Where it shows

- **History list:** the gym day header gets a second line: "⌚ 1h 12m at the gym · ♥ 118 avg · 156 peak · 412 kcal".
  Standalone activities are small cards under their day: icon, name, time, duration, distance, heart rate, calories.
  Tapping one shows the same facts larger, with "Open in Fitness".
- **Calendar and Weeks:** a second dot colour for days with only other activities; Weeks adds "+2 other activities".
- **Workout detail:** when a visit has exactly one GymLog workout, its header shows the watch line too.
- **Recap (week, month, year):** "Time at the gym", "Heart rate at the gym", "Active calories", and an "Other
  activities" list by type (count, time, distance). The headline adds "+ 2 other activities".
- **Never mixed in:** sets, volume, records, lift trends, muscle coverage and "not trained" stay lifting-only.

### First launch and existing users

- The welcome grows from 3 steps to 4, one question per screen (`App/Features/Welcome/WelcomeView.swift`): units,
  weekly goal, **Apple Health**, then **file import / Start logging**. Johnny said the layout is good (2026-12-31); the
  visual style (colours, buttons) is open, see "Design direction" below.
  - **The ask:** GymLog's icon linked to the Health heart (soft pulse), "Already wear an Apple Watch?", a two-row
    preview of what you get, "GymLog only reads it. Your data stays in Apple Health.", Connect Apple Health, Not now.
  - **The payoff:** right after the permission sheet, a count ("214 workouts found, going back to March 2021"), chips
    per activity type, and the latest three sliding in one by one. With nothing found: how to allow GymLog in the
    Health app. Reduced motion: no pulse, no stagger.
  - References studied in the open-ui library (learned from, nothing copied): Yazio 1405705674 (icon-link-heart hero,
    progress bar, one bottom button), Thru 1303534044 (one question, "Connect Apple Health" wording), Run Receipt
    1187720920 (staggered list after connecting; from its notes only).
- Existing users (Johnny): a one-time card at the top of History, "See your Apple Watch workouts here · Connect", and
  the same switch in Settings.

### Settings

- "Apple Watch workouts: which app records your gym session?" **Apple's Workout app / GymLog / None**, replacing the
  "Record on Apple Watch" switch. With Apple's Workout app, GymLog never wakes its watch app and never writes its own
  Health workout, so nothing is ended or duplicated. Existing installs keep their current behaviour (on = GymLog,
  off = None) until changed.
- "Show Apple Health workouts" on/off.
- Johnny wants the Settings menu redesigned at some point. Not part of this build.

## Design direction (decided 2026-12-31)

Johnny chose a theme-only change: **the layout of every screen stays exactly as it is.** Earlier mock-ups that moved
things around (a list in place of the template grid, a restructured Profile) were rejected, and so were a condensed
font and a paper "logbook" look.
- **Base:** graphite and chalk with depth (shaded cards with a lit edge and a shadow, a soft glow at the top of each
  screen). An all-grey version felt lifeless, so colour came back.
- **Colour per tab ("the mix"):** Profile and Recap pink `F07FD0`; Start, the workout screen, widgets and the watch
  sky blue `4FA8FF`; History and Exercises indigo `8590FF`.
- **Ruled out:** violet (same hue as the drop-set purple) and teal or cyan (too close to the green that means done).
- Green done, gold record, red danger, orange warm-up and purple drop set keep their meaning.
- Built on branch `theme-iron` as its own build (15), before the Health work. The Health screens use these colours.

## Build packages (Opus builders; one heavy agent at a time on this Mac)

| Pkg | Owns | Depends on |
|---|---|---|
| A core | GymCore: `HealthActivity`, `ActivityKind`, `ActivityMatcher`, recap additions; tests fail-first | none |
| B reader | `App/Health/HealthActivities*.swift` (query, cache, observable store), fake data for `-gymlogHealthFake`, permission, the Settings choice, watch-wake gating | A |
| C screens | History header line and activity cards, Calendar/Weeks, workout detail line, Recap lines, welcome step, connect card, `docs/PRIVACY.md` | A, B's fake |
| Verifier | Tries to break matching, double counting, the watch gating, a refused or empty Health, deleted workouts | always |

Never-land files touched: none planned in storage or backup. `Info.plist`/`project.yml` only if the permission wording
changes. Estimate: one build (15), about a day of agent time plus the 2-hour UI run.

## Only a real phone and watch can confirm

- The permission sheet, and that heart rate and calories come through for a workout recorded by Apple's Workout app.
- That choosing "Apple's Workout app" really stops GymLog ending his recording.
- How long the first load takes with years of watch history.
- A new workout appearing after he ends it on the watch.

## Decisions for Johnny (defaults marked)

1. **Does a watch strength session with no logged sets count as a gym day?** Default: **no for the numbers** (gym days,
   weekly goal and streaks stay "days with logged sets"); it shows as an activity card named Strength Training. The
   other option makes a tester's past watch sessions count from day one, but changes Johnny's own totals.
2. **Who records on the watch by default for new users?** Default: **Apple's Workout app** when Health is connected
   (nothing to set up, works for every sport); GymLog's watch recording stays as a choice.
3. **Do other activities count toward the weekly goal?** Default: **no**, the goal stays gym days. Later option: a goal
   of "active days".
4. **Logging a sport by hand without a watch.** Default: **later**; it needs a new stored record and is not
   Health data, so it can go in backups.
