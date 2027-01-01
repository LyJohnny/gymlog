# Launch-readiness review (Fable, 2026-12-31)

Question: could a few hundred outside testers use GymLog tomorrow? The review kept to Johnny's stance: simple, log fast,
understand your progress, no programs or coaching. It was walked on a fresh iPhone 18 Pro simulator (iOS 27.2,
master 8e40d46). Screenshots were in /tmp/gymreview (not kept). Not checked: the watch, widgets, Live Activity, a real phone.

Verdict: not ready, mainly because a fresh install loads Johnny's own history. The logging loop itself is solid and fast.

## Ranked actions

| # | Impact | Effort | What to do |
|---|---|---|---|
| 1 | High | S | Tester builds start empty: no bundled CSV, no "Import Built-in History" (`FirstLaunchImport.swift:88-92`). |
| 2 | High | M | kg/lb setting (display and input; storage stays lb) and cm for height (`SettingsScreens.swift:38`). |
| 3 | High | S | Fix the "Sets per body part" bars drawn over their labels (`ProfileView.swift:309-322`, seen on iOS 27.2). |
| 4 | High | M | Three-step welcome: units, weekly goal, start empty or import. |
| 5 | High | S | Empty Start gets a real "Create template" button and 2–3 starter templates (`StartView.swift:131`). |
| 6 | High | S | "Next" after reps ticks the set and starts the rest. |
| 7 | Med | S | "Save as template" on the finish screen (today only in History's "…", `WorkoutCard.swift:152`). |
| 8 | Med | S | Finish prompt: drop blank sets silently; ask only about sets with numbers. |
| 9 | Med | S | No "record" celebration on an exercise's first session. |
| 10 | Med | M | Slim Profile: drop the lifetime tiles; "Top exercises 1RM" → going up / flat / slipping lines. |
| 11 | Med | S | "Not trained in N days: chest, back" on Start. |
| 12 | Med | S | Labels under the tab icons, "Account" → "Settings", label or drop the chain ("Focus metric") icon. |
| 13 | Med | S | Muscle figure collapsed by default in a workout; explain notifications before the system prompt. |
| 14 | Med | M | iCloud backups on, privacy manifest and policy link, fix the decimal comma and forced `en_US` formatters. |
| 15 | Low | M | Supersets, plate calculator, Hevy or generic CSV import. |

## Other findings

- **Personal leftovers:**
  - The default video channel is "Jeremy Ethier" (`ExerciseVideo.swift:7`).
  - Workouts with no saved time zone are read as New York.
  - The App Store Connect app is named "GymLog Personal".
  - The only import is a Strong CSV.
- **Tap count for the core loop:**
  - From a template with last time's numbers filled in: about 4 taps.
  - A brand-new user logging one set: about 15 taps, including notification, discard and finish prompts.
- **Metrics that help:**
  - The Recap body map with "Not trained: …" (the best insight in the app).
  - Gym days against the weekly goal.
  - Muscles this week against the 4-week average.
  - Recent PRs, per-exercise charts and Recap gains.
- **Metrics that are noise:**
  - The lifetime tiles.
  - This week vs last week compared mid-week.
  - 1RM with a red arrow on every row.
  - Three charts per exercise.
- **Simpler insights to add:**
  - Per lift, going up / flat / slipping, with the real sets behind it.
  - "Not trained in 10+ days".
  - Stuck lifts (4+ sessions with the same weight and reps).
  - Weekly sets per muscle against your own normal.
  - "9 of the last 12 weeks on goal" instead of the streak tiles.
- **How it could stand out:**
  - "Log fast. See what you're skipping."
  - One-line verdicts instead of dashboards.
  - No account, no feed, no plan; data stays on the phone and in your own iCloud.
  - The fastest repeat workout.
  - Recaps worth sharing.
  - Strong is a fast logger with thin stats. Hevy is a social feed plus routines. Fitbod and Alpha Progression tell you
    what to do.
