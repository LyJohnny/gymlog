# GymLog spec

Goal: Johnny can cancel Strong. Same flow he uses today, his full history carried over, rest timer that
notifies him, a Live Activity, widgets and a watch app. Then a few things Strong doesn't do.

## How Johnny actually trains (from his export)

- 1,349 workouts since 2024-03-25, 21 exercises, all lbs, no RPE, no per-set notes, some workout notes.
- **Every workout is ONE exercise.** He starts a template per machine ("Chest Press Machine" -> Chest Press (Machine)),
  does 3-4 sets (sometimes up to 8-10 for unilateral work: "odd = left, even = right"), finishes, walks to the
  next machine, starts the next template. A gym visit is 3-6 of these back to back, 5-14 min each.
- Rest timers are per set and vary inside a workout (e.g. 1:30 after set 1, 1:40 after the rest). 45 s to 2:15.
- So: starting a template must be 1 tap, finishing must be 1-2 taps, and the Start screen is the home screen.

## Visual style (match the recordings in docs/reference)

Dark only. Flat, dense, no gradients. Strong's layout, "Graphite blue" look (restyle 2026-12-10). Tokens live in
`App/Theme.swift`; widgets (`WidgetColors`) and the watch (`WatchTheme`) copy the same values.

| Token | Value | Use |
|---|---|---|
| bg | #0E1116 | screen background |
| card | #171C23, radius 14 continuous, no border | template/history/paused cards, each exercise in a workout, chart cards |
| cardBorder | #232A33 | hairline only where needed (header rule, keypad top edge, toast) |
| field | #222933, radius 8 (pills) / 10 (fields, buttons) | number pills, inset fields, keypad keys, quiet icon buttons |
| text | #F2F5F8 | primary (15.6:1 on card) |
| textDim | #8792A0 | secondary, "Previous" column, captions (6.0 bg / 5.4 card / 4.6 field / 4.5 goodRow) |
| accent | #3EA6FF | links, exercise names, primary buttons, rest bar |
| onAccent | #06121F | text on solid accent (7.3:1; white would be 2.6:1) |
| accentTint | #123152 | quiet buttons ("Add Exercises", "..." chips), rest line under an unchecked set, rest-bar track |
| good | #34D17A | Finish button, completed check, done rest time |
| onGood | #06210F | text/icon on solid good (8.6:1) |
| goodRow | #12301F | whole completed set row (and its rest line) |
| danger | #FF5A52 on #3A1A1C | Cancel/Delete Workout (5.1:1) |
| gold | #FFC233 on #352B16 | PRs, trophies, finish stars |

Shared styles (Theme.swift): `cardStyle()`, `insetField()`, `PrimaryButtonStyle` (`.primary` accent / `.good` /
`.danger` / `.tint` quiet), `.pressable` (pressed shrink+dim for custom-drawn buttons), `ChipLabel`.
Type: 26 bold screen/sheet titles, 17 semibold section and exercise titles, 15 body, 13 dim captions; changing
numbers use monospaced digits.
Dynamic Type (2026-12-10): app text uses `.appFont(size, weight)` (Theme.swift), which is exactly that size at the
default text size and scales like the nearest text style; icons inside fixed-size buttons stay fixed. At accessibility
sizes the history card stats stack and Profile "Top exercises" puts the 1RM under the name.

Font: system (SF), bold titles. Set-row numbers are semibold 15-16 pt. Tab bar: 5 tabs,
Profile / History / Start Workout (+, centre, default) / Exercises / Measure.

## Screens

### Start Workout (default tab)
- Large title "Start Workout", search icon top right (search templates).
- Full-width accent button "Start an Empty Workout" (no "Quick Start" label).
- One heading row "Templates 21" with "+ Template" and ONE "..." menu: Start with One Tap, Show (By Body Part / One
  List), Sort By (Recent (Done Today Last) / Default Order / Name / Last Performed).
- Then a 2-column grid of cards (height follows the content; cards in a row match the taller one): name (bold, 2 lines), exercise list (dim, small),
  bottom-left clock icon + last performed ("7 days ago", "12 minutes ago", or a date when > 30 days). "..." chip per
  card: Edit, Rename, Duplicate, Move to folder, Delete (confirm).
- GymLog extra: the grid is grouped under body-part headers (default, "By Body Part" in the Templates "..." menu;
  "One List" there gives the flat grid). Fixed order Legs, Chest, Back, Shoulders, Arms, Core, Full Body, Cardio,
  Other; only groups with templates show. A template's group = its FIRST exercise's body part (no exercises ->
  Other). Header "Legs 7" with a chevron: tap to collapse/expand, remembered. Inside a group the "Sort By" order
  order applies (most recent first by default). Search shows a flat result grid. Logic: `GymCore/BodyPartGrouping`.
- Tap a card -> template preview sheet (exercises, last performed) with a big "Start Workout" button.
  GymLog extra: long-press or a setting "Start templates with one tap" skips the preview (default ON for Johnny).
- If a workout is already active, starting another asks: Resume current / Finish it and start new / Cancel.
- GymLog extra, "Today" strip above templates when he has trained today: chips of what's done ("Chest Press 4 sets")
  and templates done today get a green check on their card.

### Active workout (sheet over the tabs, swipe down to minimise)
- Minimised: bar above the tab bar with the workout name and, when resting, "Rest Timer - 1:35" in accent. Tap to expand.
- Header row: left = timer button (clock icon; while resting it becomes an accent pill with the live countdown; tap
  opens the timer panel), right = green "Finish".
- Title (bold 22) + "..." chip: Edit Workout Name, Adjust Start/End Time, Add Note. Then date and live elapsed time.
- Per exercise: name in accent (tap -> exercise detail), a "..." chip: Add Note, Add Warm-up Sets, Replace Exercise,
  Set default rest timer, Remove Exercise. A second chip opens "Focus metric": Total Volume, Volume Increase (vs last
  time), Total Reps, Weight/Rep.
- Set table columns: `Set | Previous | lbs | Reps | check`.
  - Set number is a button -> set type menu: Normal, Warm-up (W, orange), Drop set (D, purple), Failure (F, red),
    Delete set. Swipe left on a row also deletes.
  - Previous = same set index from the last completed workout containing this exercise ("90 lb x 9"), dim. Tap it to
    copy into the fields.
  - lbs and Reps are pills; placeholder (dim) = template/previous value; checking a set with empty fields uses the
    placeholders.
  - Check: marks the set done (row turns goodRow, check turns solid good), light haptic, starts that set's rest timer.
    Unchecking cancels the timer if it belongs to that set.
- Under each set: a thin line with the rest duration centred ("1:40"), accent when pending, good when the rest was
  taken. Tap to edit the duration (wheel/picker, 5 s steps, or off). The running timer replaces that line with a tall
  accent progress bar showing the countdown; the bar empties toward the left.
- "+ Add Set (1:40)" (copies last set's weight/reps/rest). Then "Add Exercises" (accentTint) and "Cancel Workout"
  (danger, confirm in the workout prompt below).
- Workout prompt (refine 3, `App/AppPrompt.swift`): dimmed backdrop, centred card, bold title, one line, stacked
  full-width buttons; backdrop tap = the safe choice. Used for "Cancel Workout?" (red "Cancel Workout" / "Resume"),
  "Finish Workout?" (Complete Unfinished Sets / Discard Unfinished Sets / Cancel) and "Discard Workout?" on a paused
  card. Other confirmations (delete template, exercise, entry) stay system dialogs.
- Muscle strip (refine 3) under the workout title: small front/back figures, "1 of 2 muscle groups done" and "To do:
  ...". Primary muscles of exercises with a ticked set = accent (done), of the rest = dim blue (to do). Chevron
  collapses it to one line (remembered); tap opens a larger diagram with a done / to-do checklist.
  Logic: `GymCore/MuscleCoverage.workoutStatus`.
- Custom keypad (not the system keyboard) when a field is focused: digits, ".", backspace, hide-keyboard,
  -/+ stepper (weight: step by exercise increment, default 5 lb, 2.5 for dumbbells; reps: 1), "Next" (moves lbs ->
  Reps -> next set's lbs; on the last field it says "Done"). RPE key on the reps field opens an RPE picker (6-10 by .5).
- Timer panel (shown in place of the keypad when resting and no field is focused, or via the timer button):
  big circular Pause/Resume, -/+ (15 s), Reset, Skip.
- Finish: if there are unchecked sets ask "Finish workout? Unfinished sets will be discarded" (Complete unfinished /
  Discard unfinished / Cancel). Then the summary screen: stars, "Great job!", "You completed your 1,350th workout",
  a history-style card (duration, volume, PR count, best set), PR list. If values differ from the template:
  "Update Template?" -> "Update Values" / "Keep Original" (GymLog extra: a setting "Always update template values"
  default ON, so he is not asked 5 times per gym visit).
- An active workout survives app kill (it is just a Workout with `endedAt == nil`).

### Rest timer behaviour
- Starts when a set is checked, using that set's `restSeconds` (0/off = no timer).
- Stored as `restEndsAt: Date` + `restTotal` + owning set id, persisted in the app-group defaults.
- When it ends in the foreground: haptic + short sound + toast "Rest complete. Next: 90 lb x 8 (set 3 of 4)".
- In the background: a local notification scheduled for the end time (time-sensitive, sound), title "Rest complete",
  body "Next: Chest Press (Machine) - 90 lb x 8 (set 3 of 4)". Rescheduled on +/-/pause, removed on skip.
- Live Activity (lock screen + Dynamic Island): app name, countdown bar (`ProgressView(timerInterval:)`; the countdown
  sits on a dark pill so it stays readable over the light fill),
  "Next set: 90 lb x 8 (Set 3 of 4)", Skip button (App Intent). When not resting during a workout, the activity shows
  the workout name and elapsed time. Ends when the workout finishes.
- Actual rest taken is saved on the set (`restTakenSeconds`) for stats.

### History
- Inline title "History" (refine 3; the large title and the pull-down search drawer made the header jump). One fixed
  header above the content: List / Calendar / Weeks picker, then in List mode an always-visible search field
  ("Workout or exercise") and the Exercise / Body Part filter chips. The picker never moves between modes.
- Grouped by month ("NOVEMBER 2026"). GymLog extra: inside a month, workouts on the same day are grouped under a
  day header ("Tue, Nov 24 - 5 exercises - 52 min - 9,340 lb") because his workouts are single-exercise.
- Card: name, date (start time instead when under a day header; VoiceOver still reads the date), clock + duration, weight icon + volume, trophy + PR count, then two columns "Exercise" (e.g.
  "4 x Face Pull (Cable)") and "Best Set" ("40 lb x 11"). "..." chip: Edit, Save as template, Delete (confirm).
- Tap -> workout detail (all sets, rest times, notes, PR badges), "Perform again", edit.
- Calendar: continuous vertical months, Mon-first, workout days = filled dark circle with a small green check badge.
  Tap a day -> jumps to that day in History.

### Exercises
- Searchable list, category filter (body parts are the sections and jump chips; the old body-part dropdown is gone).
  Row: name, second line = equipment under a body-part header, body part in flat lists (search, Used First), times
  performed. List thumbnails: own photo, exact drawing, else the muscle diagram ("Similar" drawings only on About).
- Order switch (arrows chip right of the filters), remembered: "By Body Part" (default) = sticky body-part sections
  in the Start order, each with used exercises first (most performed) then the rest A-Z, plus a row of body-part
  chips that jump to a section; "Used First" = a "Used (N)" section then A-Z letters. Searching in body-part mode
  shows one flat list (no headers, no chips); a body-part filter shows just that group.
- The add-exercise picker (workout and template editor) uses the same body-part sections (used first, then A-Z);
  a search (name or body part) is one flat list.
- "New" creates a custom exercise (name, category, body part).
- Detail has 4 tabs like Strong: About (notes/instructions), History (every session's sets), Charts (best set est. 1RM,
  max weight, total volume, best-set reps over time; Swift Charts with 3M / 1Y / All), Records (est. 1RM, max weight,
  max volume, best reps at each weight; a "lifetime" table).
- Categories: barbell, dumbbell, machine/other, cable, weighted bodyweight, assisted bodyweight, reps only, cardio,
  duration. They decide the set-row fields: weight+reps (most), (+lbs)+reps, (-lbs)+reps, reps, distance+time, time.

### Profile
- Body card at the top (refine 3): Height (feet + inches wheels; stored as a `.height` BodyMeasurement in inches,
  not listed under Body Measurements) and Weight (latest body-weight entry; tap -> the Body Weight screen).
- "Muscles this week" starts with "This week so far": front/back figures coloured by working sets this week (primary
  muscle 1 per set, secondary 0.5; tiers 1-4 / 5-9 / 10+), a legend and "Not hit yet: ...". Same Monday week as the
  rest of Profile, finished workouts only. Logic: `GymCore/MuscleCoverage.weekScores`.
- Workouts-per-week bar chart (last 8 weeks, goal line; goal in settings), totals (workouts, gym days, volume), streak
  in weeks, this-month gym days. Settings gear: units (lb only for now but keep the setting), default rest, timer
  sound/haptics, one-tap start, always update template values, weekly goal, Import Strong CSV (file picker),
  Export CSV (Strong-compatible format), Apple Health (write workouts).
- First launch: if the store is empty, import the bundled export automatically with a progress screen, then show
  "Imported 1,349 workouts".

### Measure
- Body weight, body fat %, and the usual tape measurements (neck, chest, waist, hips, biceps, thighs...). Each: list of
  entries + line chart, add entry with date.

## Data model (SwiftData, in GymCore)

- `Exercise`: id, name (unique), categoryRaw, bodyPartRaw, notes, isCustom, weightIncrement?, defaultRestSeconds?
- `WorkoutTemplate`: id, name, folderName?, notes, sortOrder, createdAt, lastPerformedAt?; `exercises: [TemplateExercise]`
- `TemplateExercise`: order, exercise, notes; `sets: [TemplateSet]` (order, typeRaw, weight?, reps?, seconds?, restSeconds)
- `Workout`: id, name, startedAt, endedAt? (nil = active), notes, templateID?; `entries: [WorkoutExercise]`
- `WorkoutExercise`: order, exercise, notes; `sets: [SetEntry]`
- `SetEntry`: order, typeRaw, weight?, reps?, distance?, seconds?, rpe?, completedAt?, restSeconds, restTakenSeconds?, isPR flags
- `BodyMeasurement`: kindRaw, value, date
- Relationships cascade-delete downward. Arrays are sorted by `order` through helper accessors (SwiftData does not
  keep order).

## Strong CSV import

Columns: `Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE`.
- A workout = unique (Date, Workout Name). Date is local time `yyyy-MM-dd HH:mm:ss`.
- Duration strings: "8m", "1h 5m", "45s" -> endedAt = startedAt + duration.
- `Set Order` is a number, or a letter marker (W warm-up, D drop, F failure), or the literal `Rest Timer`: that row
  is not a set; its `Seconds` is the rest for the set just before it.
- Workout names have trailing spaces in his data ("Leg Curls "): trim.
- Exercises are created on the fly; category inferred from the "(Machine)/(Cable)/(Barbell)/(Dumbbell)/(Assisted)"
  suffix and from the built-in library; body part from the library.
- Templates are rebuilt from history: for each distinct trimmed workout name take its most recent workout; if several
  names resolve to the same exercise list keep only the most recently used. Expect 21 templates for his file.
  Template set values = that workout's sets and rests.
- Idempotent on (startedAt, name). Runs on a background `ModelContext`, batches saves.
- PR flags are computed after import in one chronological pass.

## Records / stats

- Volume = sum(weight x reps) of completed non-warm-up sets.
- Estimated 1RM: Brzycki `w * 36 / (37 - reps)` (what Strong uses, so his numbers match), reps == 1 -> w;
  ignore sets over 12 reps for 1RM records.
- PR types per exercise: max weight, best est. 1RM, max set volume, max reps at a weight. A set gets a PR badge when
  it beats everything strictly earlier.

## Widgets (WidgetKit, read the shared store)

- Small "This week": gym days this week vs goal, streak.
- Medium "Last workout / Up next": last gym day summary + the 2 templates he has gone longest without doing.
- Lock screen: circular (days this week), rectangular (last workout name + how long ago).
- Rest-timer Live Activity as above.

## Watch app

- Template list (same order as phone) -> start. Active workout screen: exercise name, set n of m, weight and reps
  adjustable with the Digital Crown, big "Done" button -> rest countdown ring with haptic at the end, Skip, +15 s.
  Finish button. Heart rate if a HealthKit workout session is running.
- Phone is the source of truth; WatchConnectivity carries the active workout state and commands both ways. If the
  phone is unreachable the watch queues completed sets and sends them later.

## Research notes (Strong help centre + r/strongapp, Dec 2026)

- Strong's default rest is 2:00; per-exercise durations with separate warm-up and working-set values.
- Warm-up sets are excluded from volume, charts and records.
- Records tab: all-time bests plus best actual lift per rep count (1-12) next to a predicted best.
- Focus metric options: total volume, volume increase %, weight/rep, total reps, reps/set.
- Measurements: weight, body fat %, caloric intake, then neck, shoulders, chest, L/R bicep, L/R forearm, upper abs,
  waist, lower abs, hips, L/R thigh, L/R calf.
- Strong home-screen widgets: workouts per week, calendar (month + weekly streak), activity. No lock-screen widgets.
- Strong watch: routine list -> overview of sets -> set screen (crown changes weight/reps, Next, Finish on last set),
  rest timer adjustable with the crown, header rotates heart rate / time / calories. Top complaint is Live Sync losing
  or un-checking sets, so GymLog's watch sync must be idempotent (commands carry set ids, replays are harmless).
- Strong has three CSV layouts (classic comma, per-row unit columns, semicolon metric with `Weight (kg)`).
  Johnny's file is the classic one. The importer should read columns by header name and reject unknown layouts with a
  clear message rather than mis-import.
- Most-requested things Strong lacks (candidates for "better than Strong"): per-muscle weekly volume / heat map,
  completing a set from the lock screen, free progress charts, rep ranges and automatic progression suggestions.

## Later (not tonight)

- Gym check-in email (Fitness Factory "You earned a point") as an automatic check-in source.
- iCloud sync/backup, plate calculator, supersets, photos.
