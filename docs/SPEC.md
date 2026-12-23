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

## Visual style: "Scoreboard" (pass 4, 2026-12-11; brief in docs/DESIGN-PASS4.md; pass 6 changes below)

Dark only. The numbers are the brand: quiet graphite chrome, big confident numerals, one electric blue that only
means "live" or "the main action", green only for done, gold only for records. The app owns its frame: custom
header on the four root screens, its own floating Liquid Glass icon-only tab bar after Instagram's iOS 26 bar (pass 9)
with the "now playing" workout bar as a glass capsule just above it, its own prompt cards.
Tokens live in `App/Theme.swift`; widgets (`WidgetColors`) and the watch (`WatchTheme`) still use the pass-3 values
(same colours; their restyle is a later item that needs the real phone).

Rules: (1) blue = live or primary only (running rest, focused field, Start tab, one main button per screen; everything
else tappable is white or grey); (2) standard system font only, regular width, no
custom, expanded or condensed faces anywhere (pass 6, owner: "I dont want weird fonts"; the expanded `displayFont`
is gone): hero numbers are SF Pro Bold with monospaced digits (`numberFont`); (3) actions are capsules, containers
20-radius cards, inputs 10-radius; (4) glass only on the floating tab bar and the workout row above it (pass 9), nowhere else; (5) never slower: set table, keypad and rest timer keep their structure.

| Token | Value | Use |
|---|---|---|
| bg | #0E1116 | screen background |
| card | #171C23, radius 20 continuous, no border | template/history/paused cards, each exercise in a workout, the tab bar and workout row with Reduce Transparency |
| cardBorder | #232A33 | hairline: rest lines, column rules, underline-tab baseline |
| field | #222933, radius 10 (pills, fields) / 12 (square keys) | number pills, inset fields, keypad keys, quiet capsules, header icon circles, the tab bar's lens with Reduce Transparency |
| stroke | white 6% | 1 pt edge on floating things (prompt card) |
| scrim | black 55% | behind prompt cards |
| text | #F2F5F8 | primary, exercise names (15.6:1 on card) |
| textDim | #8792A0 | secondary, overlines, "..." glyphs, idle tab icons (the dimmest text allowed) |
| accent | #3EA6FF | running rest (bar, header pill, mini-bar countdown), Start tab, one main button per screen |
| onAccent | #06121F | text on solid accent (7.3:1) |
| accentTint | #123152 | idle Start tab capsule, rest-bar track |
| good / onGood / goodRow / goodLine | #34D17A / #06210F / #1A4A30 / #2E7A4E | Finish, completed check/row/rest line (pass 10: row was #12301F, too easy to miss) |
| doneFaint / doneDrop / doneFailure / doneAccent | #A9BDB2 / #CDB0FF / #FF9A90 / #7CC4FF | on a completed row only: Previous column, D / F letters, RPE tag (each >= 4.5:1 on goodRow; textDim, drop, failure and accent drop under it) |
| danger / dangerBg | #FF5A52 / #3A1A1C | destructive (plain red text on pages, filled only in prompt cards), save-error banner |
| gold / goldTint | #FFC233 / #352B16 | PRs, trophies, the finish "new record" banner, the finish stars |
| barIdle | #3A4452 | chart bars under the goal, inactive dots |
| muscleSecondary | #295A86 | secondary muscles, "to do" in the workout muscle strip |
| heat1-4 | #1D4268 / #2A6BB0 / #3EA6FF / #8CCBFF | weekly muscle load 1-4 / 5-9 / 10-14 / 15+ sets (not wired yet) |

Type (all `appFont`, so everything scales with Dynamic Type): `titleFont(size)` = SF Pro Bold, standard width,
tracking -0.4 (root screen titles 30); `numberFont(size)` = bold, standard width, monospaced digits, no
tracking, big numbers only (stat tiles and This week 30, finish numbers 32, timer ring 44); user-typed names 24 bold standard width;
card/exercise titles 17 semibold; body 15; captions 13 textDim; `Overline("...")` = 11 semibold, tracking 0.3 (was 0.8), drawn
uppercase but read by VoiceOver as written (column heads, group heads, stat labels). Hero numbers: one line,
`minimumScaleFactor(0.6)`, stop growing at accessibility 2 (`heroNumber()`).

Components (App/UI/ and Theme.swift): `ScreenHeader` (overline + `titleFont` title, scrolls away, root screens hide the
navigation bar; title id `screenTitle-<title>`), `HeaderIconButton` (40 pt field circle, 44 pt hit), `SearchField`
(id `searchField`), `UnderlineTabs` / `PillPicker` (buttons `seg-<title>`), `AppTab` (tab labels, ids and icons),
`GymTabBar` / `TabPager` (`App/UI/GymTabBar.swift`, `TabPager.swift`; UI tests find the bar as `tabBar` and its buttons as `tab-<id>`), `PrimaryButtonStyle` (52 pt capsules: `.accent`, `.good`, `.tint` neutral,
`.danger` prompt-only, `.plainDanger` red text), `ChipLabel`/`EllipsisLabel` (grey "...", no fill), `AppPrompt`
(PromptCard: radius 24, stroke, main action first, safe choice last as plain text, light-tap haptic when destructive),
`Haptics` (prepared generators, gated by the Haptics setting: start medium, check rigid, uncheck soft, keypad soft /
Next light / minus-plus selection, finish success, destructive prompt light tap (pass 6, was the warning buzz), tab change selection; rest end success
notification in `WorkoutSession`, watch rest end `.notification`).
Spacing: 4-pt grid, screen margin 16, card padding 16.
Motion (pass 8, `Motion` in Theme.swift): only where a state changes in the active workout (tick, add set, add
exercise, a rest starting or ending) and on Finish. Springs (`.snappy(0.28)`), every step under 350 ms, interruptible;
Reduce Motion = nothing moves or scales, colours still fade (0.15 s). Nothing else in the app animates for show.

Tab bar (pass 9, after Instagram's iOS 26 bar; replaced pass 7's flat Claude-app bar, which replaced pass 6's system
glass bar): a floating Liquid Glass capsule (`glassEffect(.regular.tint(bg 55%))`), 312 x 62 pt, centred, its bottom
edge 24 pt above the screen's bottom edge. Four icon-only tabs on 74 pt slots (8 pt inner padding), 23 pt medium, all
`text` white: outline when idle, `.fill` when selected: Profile (person.crop.circle) / History (clock) / Start
(play.circle, default; pass 10, was plus.app, which read as "add something new") / Exercises (dumbbell, drawn at
0.9 for optical balance). "Start an Empty Workout" uses the same play.circle; Resume keeps play.fill; a plus only
ever means add (add set, new template, new exercise, add entry). Behind the selected icon a soft lens,
white 13%, 80 x 52 capsule; it follows a swipe continuously and slides on a tap (spring 0.3/0.86). No labels, no
accent in the bar. Shrink: after 24 pt of scrolling down (finger or momentum) the whole capsule scales to 0.84 towards
its bottom edge (every tab still tappable); 12 pt of scrolling up, reaching the top, or changing tab brings it back
(spring 0.32/0.86). Content scrolls under the glass; pages' extra bottom safe area = the bars' height from the screen
bottom + 8 pt minus the home-indicator inset, so every tab's last row ends above the bar. The keyboard covers it.
Reduce Motion: no lens glide or shrink animation. Reduce Transparency: opaque `card` capsule with a `cardBorder` edge,
`field` lens. Buttons: labels "Profile", "History", "Start workout", "Exercises", selected trait, ids `tab-<id>`,
container `tabBar`; Large Content Viewer on long press at accessibility sizes. Tap = the page changes at once,
selection haptic. Tapping the tab you are on: with a screen pushed it goes back to the tab's first screen (scrolled where
it was); at the first screen it scrolls to the top (History's calendar: back to this month, at the bottom). The bar comes
back to full size either way; no haptic.
Bottom fade (`BottomFade`, RootView.swift): what scrolls behind the bar and the workout row dims into `bg`: starts 40 pt above
the topmost capsule, 70% at its top, ~95% from just below there to the screen's bottom edge. It follows the bar when it
shrinks and never takes a touch. Reduce Transparency: solid from the topmost capsule down.
Workout row (minimised workout): a 48 pt glass capsule as wide as the bar, 8 pt above it (follows the bar's top down
when it shrinks; opaque `card` with Reduce Transparency); name left, rest countdown in accent (thin progress line) or
elapsed time in grey right, chevron up. Tap opens the sheet.
Pages (`TabPager`, `App/UI/TabPager.swift`): the four root screens side by side, one page wide, each in its own
UIHostingController that is never removed, so each keeps its scroll position and navigation path. The selected page is
built first; the others one per main-queue turn shortly after launch, nearest first (never while the pages move or he
scrolls), or when a drag begins; a page's root is set once (pass 9: re-setting it on each tab change re-ran every screen's body right after
release). At rest the other pages are `isHidden` (no drawing, touches, VoiceOver or
status-bar scroll-to-top); every page but the selected one is `accessibilityElementsHidden`, also while it slides out.
Pages never disappear, so screens that refresh on showing (Profile stats, Exercises counts) use `onTabShown`,
which runs 0.4 s after the pages are at rest (so the refresh never lands in a settle or in the frame of a tab tap).
Launch: the launch screen is plain `bg`; the app's first frame is Start's title and the bar (`LaunchFrame`), the Start page
follows a frame later, the other pages after that.
Swipe sideways (`App/UI/TabSwipe.swift` decides when, `TabPager` moves the pages by frame in UIKit, no SwiftUI update
per frame): the pages follow the finger 1:1, both neighbours visible; at the first/last tab they rubber-band (iOS curve, at most half a page). Release: position +
velocity x 0.2 s past half a page commits one tab, otherwise back; the pages spring from where they are with the
finger's speed (own spring, response 0.34, damping 0.92; a new drag catches it mid-flight). The bar's lens follows the
drag continuously; the filled icon changes at release. Reduce Motion: nothing follows the finger, the tab changes at once on release.
Never on a pushed screen (system swipe-back wins), the bar or the workout row, the workout sheet, inside a sideways
scroller (chip rows), slider, picker or switch; only for a clearly sideways move (|vx| > 1.5 |vy|), so vertical
scrolling wins; a leftward drag that starts on a list row is left to the row's swipe actions (a fast one is still the
full-swipe Delete). Measure lives in Profile.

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
- Minimised: the workout row just above the tab bar with the workout name and, when resting, the countdown in accent. Tap to expand.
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
  - Check: marks the set done (row turns goodRow, check turns solid good), rigid haptic, starts that set's rest timer.
    Unchecking cancels the timer if it belongs to that set.
    Tick motion (pass 10, measured frame by frame on Johnny's recordings at 60 fps): haptic first (rigid, full
    intensity, before any model change), then in the same frame the row turns goodRow and the check solid good (no
    fade, no pressed dimming), the focused field's ring fades (0.15 s), and the row's contents grow to 1.044 in 50 ms,
    hold 90 ms and are back by 260 ms. 80 ms after the tap the keypad gives way to the timer panel and the rest line
    grows into the tall bar (`.snappy(0.18)`), pushing the rows below down. The tick is saved 0.35 s later, a fixed
    deadline that later ticks never push back (any other save or leaving the app saves it sooner); the rest it starts
    is stored (App Group, notification, Live Activity) only with that save, and a stored rest whose set is not ticked
    is dropped on launch. Un-tick: soft haptic, colours change at once, the bar shrinks away, no
    pulse. Reduce Motion: colour change only. The last set of an exercise behaves the same (seen in the recording).
- Under each set: a thin line with the rest duration centred ("1:40"), accent when pending, good when the rest was
  taken. Tap to edit the duration (wheel/picker, 5 s steps, or off). The running timer replaces that line with a tall
  accent progress bar showing the countdown; the bar empties toward the left.
- "+ Add Set (1:40)" (copies last set's weight/reps/rest). Then "Add Exercises" (accentTint) and "Cancel Workout"
  (danger, confirm in the workout prompt below).
- Workout prompt (refine 3, `App/AppPrompt.swift`): dimmed backdrop, centred card, bold title, one line, stacked
  full-width buttons; backdrop tap = the safe choice. Used for "Cancel Workout?" (red "Discard Workout" / "Keep Going"),
  "Finish Workout?" (Complete Unfinished Sets / Discard Unfinished Sets / Cancel) and "Discard Workout?" on a paused
  card. Other confirmations (delete template, exercise, entry) stay system dialogs.
- Muscle strip (pass 5; was refine 3) under the workout title covers the whole DAY, since each workout is one exercise:
  "Today: Chest, Lats done" / "To do: Triceps", then front/back figures about 170 pt tall and a legend. Colours: ticked
  in this workout = accent ("Done now"), trained in another FINISHED workout started the same local day = pale blue
  `heat4` ("Earlier today"), this workout's other muscles = dim blue `muscleSecondary` ("To do"). Primary muscles
  only; warm-ups never count; a muscle already done earlier is not asked for again. Chevron collapses it to one line
  with small figures (remembered); tap opens the "Muscles Today" checklist sheet. On a small phone the figures fold
  to that one line by themselves when the keypad or timer panel comes up, so the working set stays visible (for the rest
  of that workout, unless he opens them again; the remembered choice is untouched). VoiceOver: "Worked today: chest.
  Earlier today: ... To do: triceps." Logic: `GymCore/MuscleCoverage.dayStatus`.
- Custom keypad (not the system keyboard) when a field is focused: digits, ".", backspace, hide-keyboard,
  -/+ stepper (weight: step by exercise increment, default 5 lb, 2.5 for dumbbells; reps: 1), "Next" (moves lbs ->
  Reps -> next set's lbs; on the last field it says "Done"). RPE key on the reps field opens an RPE picker (6-10 by .5).
- Timer panel (shown in place of the keypad when resting and no field is focused, or via the timer button):
  big circular Pause/Resume, -/+ (15 s), Reset, Skip.
- Rest ends in the app: the screen dims and the "Rest Complete!" card fades in (~0.1 s), stays 1.5 s (reference:
  ~1.47 s), fades out; success haptic. Tap the card to close it sooner; taps elsewhere go through.
- Finish: if there are unchecked sets ask "Finish workout? Unfinished sets will be discarded" (Complete unfinished /
  Discard unfinished / Cancel). Then the summary, with the reference's sequence (pass 10, measured at 60 fps): the
  workout shrinks (to 0.55, towards where the history card sits) and fades in 0.17 s while the summary appears; the
  history card pops from 0.6 to full size (spring, from 0.15 s); three gold stars (28/40/28 pt) pop in one after
  another over "Nice work!" ("New record. Nice work!" with a record); the numbers rise 14 pt and fade in 50 ms apart;
  a burst of 220 white-to-grey stars (300 with a record, ~40% of them gold) spreads from the header across the
  screen's width in ~0.3 s, then the stars spin and sink slowly, mostly staying in the top half, in front of
  everything, and thin out over 2.2-4 s (3-4.8 s with a record). Header stars always gold. They never take a tap: Done and the close button work at once. Success haptic. Reduce Motion:
  a 0.2 s cross-fade, no shrink, pop or stars. Reference had: stars, "Great job!", "You completed your 1,350th workout",
  a history-style card (duration, volume, PR count, best set), PR list. If values differ from the template:
  "Update Template?" -> "Update Values" / "Keep Original" (GymLog extra: a setting "Always update template values"
  default ON, so he is not asked 5 times per gym visit).
- An active workout survives app kill (it is just a Workout with `endedAt == nil`).

### Rest timer behaviour
- Starts when a set is checked, using that set's `restSeconds` (0/off = no timer).
- Stored as `restEndsAt: Date` + `restTotal` + owning set id, persisted in the app-group defaults.
- When it ends in the foreground: haptic + short sound + toast "Rest complete. Next: 90 lb x 8 (set 3 of 4)".
- In the background: a local notification scheduled for the end time (time-sensitive, sound), title "Rest complete",
  body "90 lb × 8, set 3 of 4" / "Chest Press (Machine)", buttons Done, +15 s, Open (no Done after the last set); the
  watch's own alert has the same text and buttons. Rescheduled on +/-/pause, removed on skip.
- Live Activity (lock screen + Dynamic Island): app name, countdown bar (`ProgressView(timerInterval:)`; the countdown
  sits on a dark pill so it stays readable over the light fill),
  "Next set: 90 lb x 8 (Set 3 of 4)", Skip button (App Intent). Pass 8: the exercise being done replaces the app name
  in the lock-screen header (one line, tail truncation, never pushes the button or the countdown) and sits on its own
  line above the bar in the expanded island; compact/minimal unchanged. While resting = the exercise whose set was
  just ticked, otherwise the next unticked set's, all done = the one ticked last (`WorkoutProgress.currentExercise`). When not resting during a workout, the activity shows
  the workout name and elapsed time. Ends when the workout finishes.
- Actual rest taken is saved on the set (`restTakenSeconds`) for stats, the same way however the rest ends
  (`QuickSet.restTaken`): time the timer was paused and time after its end don't count, +/-15 s and Reset do.

### History
- Inline title "History" (refine 3; the large title and the pull-down search drawer made the header jump). One fixed
  header above the content: List / Calendar / Weeks picker, then in List mode an always-visible search field
  ("Workout or exercise") and the Exercise / Body Part filter chips. The picker never moves between modes.
- Grouped by month ("NOVEMBER 2026"). GymLog extra: inside a month, workouts on the same day are grouped under a
  day header ("Tue, Nov 24 - 5 exercises - 52 min - 9,340 lb") because his workouts are single-exercise.
- Card: name, date (start time instead when under a day header; VoiceOver still reads the date), clock + duration, weight icon + volume, trophy + PR count, then two columns "Exercise" (e.g.
  "4 x Face Pull (Cable)") and "Best Set" ("40 lb x 11"). "..." chip: Edit, Save as template, Delete (confirm).
- Body diagrams (pass 5): each day header has small front/back figures (66 x 58) of what the day worked (main muscles
  accent, secondary dim blue; `MuscleCoverage.worked`, custom exercises use their body part), always on (measured:
  full-history scroll had 40-47 long frames of ~2,630 with figures vs 26-36 without, worst frame the same, simulator).
  Weeks rows have figures coloured with Profile's "This week so far" set tiers (`WeekSummary.muscleScores`, computed
  with the weeks on a background context). Workout detail and the day screen show a large diagram with a Main /
  Secondary key.
- Tap -> workout detail (all sets, rest times, notes, PR badges, muscle diagram), "Perform again", edit.
- Calendar: continuous vertical months, Mon-first, workout days = filled dark circle with a small green check badge.
  Tap a day -> that day's screen (its diagram, then its workouts).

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
- "This week" vs last week (gym days, workouts, sets, volume); with no workouts yet this week, one line instead ("No workouts yet. Last week: ...").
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

- Template list -> start. Same order as the phone's Start tab from top to bottom (its grouping and Sort By, one flat
  list; `TemplateOrder`), sent again when he changes them. Active workout screen: exercise name, set n of m, weight and reps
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
