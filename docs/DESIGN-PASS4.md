# GymLog design pass 4: "Scoreboard"

Written 2026-12-11 by the researcher (read-only pass; nothing was built, booted or tested).
Line numbers are from the working tree while the builder was mid-edit; expect a few lines of drift.
Not in scope here (builder is doing them now, but the specs below cover how they should look):
History scroll/search fix, custom cancel/discard prompt, Profile height/weight + weekly muscle diagram,
live muscle diagram in the active workout.

## 0. Three calls to confirm with Johnny (defaults are what this brief assumes)

1. Exercise names in a workout turn white instead of blue (default: yes). Blue is kept for the one live thing, the running rest timer.
2. "Great Job!" + three stars + falling stars are replaced by a numbers-first summary; stars only when there is a PR (default: yes).
3. "Start an Empty Workout" becomes a quiet grey button, because he starts every workout from a template (default: yes).

## 1. The direction

**One sentence:** the numbers are the brand. Quiet graphite chrome, big confident numerals, one electric blue
that only ever means "live" or "the main action", green only for done, gold only for records.

Why the app reads as "stock iOS" today (from the polish2/group/pause screenshots):
- System large titles with ~100 pt of dead band above them (Start, History, Profile).
- The iOS 26 glass tab bar, glass "Done"/"New" buttons, glass search field, glass pop-over prompts.
- Blue on everything tappable (21 blue "..." chips on Start; blue name + 2 blue chips + blue timer + blue rest bar + blue rest lines in one exercise card), which is exactly how the system tint behaves.
- System segmented control, Form settings, system switches.
- One text size family, no numeric voice: a 5,100 lb week and a caption look the same.

What the big apps do instead (Instagram, Venmo, Cash App, Spotify, Strava, Whoop, Hevy; from general knowledge of
those apps, not checked against today's builds): they own the header and tab bar, use icon-first flat bars, keep
colour for one job, set numbers much larger than labels, use tiny tracked uppercase labels, round their main
buttons fully, and replace system alerts with their own cards and bottom sheets.

Five rules for this app:
1. **Blue = live or primary only.** Running rest, focused field, the Start tab, one main button per screen. Everything else tappable is white or grey.
2. **Scoreboard numerals.** Short fixed titles and hero numbers use SF Pro Expanded Heavy; tables keep standard-width monospaced digits.
3. **Shape language.** Actions are capsules. Containers are 20-radius cards. Inputs are 10-radius.
4. **Own the frame.** Custom header on the four root screens, custom flat tab bar with a "now playing" workout bar, custom tabs/prompts/switches. No glass.
5. **Never slower.** Set table, keypad and rest timer keep their structure, sizes only grow, nothing adds a tap.

### 1.1 Tokens (all in `App/Theme.swift`; widgets `WidgetColors` and `Watch/WatchTheme.swift` copy the same values)

Colours. Unchanged: bg `#0E1116`, card `#171C23`, cardBorder `#232A33`, field `#222933`, text `#F2F5F8`,
textDim `#8792A0`, accent `#3EA6FF`, onAccent `#06121F`, accentTint `#123152`, good `#34D17A`, onGood `#06210F`,
goodRow `#12301F`, goodLine `#1F5A38`, danger `#FF5A52`, dangerBg `#3A1A1C`, gold `#FFC233`, goldTint `#352B16`,
warmup `#FFA43A`, drop `#B78CFF`.

New:
| Token | Value | Use |
|---|---|---|
| `stroke` | white at 6% | 1 pt edge on floating things only (prompt card, banner, tab bar top) |
| `scrim` | black at 55% | behind prompt cards |
| `barIdle` | `#3A4452` | chart bars for weeks under the goal, inactive dots |
| `muscleBase` | `#222933` (= field) | body silhouette |
| `muscleSecondary` | `#295A86` | secondary muscles (accent at 45% over card, as a solid) |
| `heat1...heat4` | `#1D4268`, `#2A6BB0`, `#3EA6FF`, `#8CCBFF` | weekly muscle load: 1-4, 5-9, 10-14, 15+ sets |

Contrast (AA): text on card 15.6:1; textDim on card 5.4:1, on field 4.6:1, on goodRow 4.5:1 (so textDim is the
dimmest text allowed anywhere); onAccent on accent 7.3:1. Grey icons need 3:1 and have 5.4:1.

Radii: `cornerRadius` 14 -> **20** (cards), `controlRadius` 10 -> **12** (keypad keys, square controls),
`fieldRadius` 8 -> **10** (number pills, check box, inset fields). Buttons with words in them are `Capsule()`.

Spacing: 4-pt grid, steps 4 / 8 / 12 / 16 / 24 / 32. Screen side margin 16 (History uses 20 today: make it 16).
Card padding 16. Gap between cards 12. Gap between sections 28. Header to first content 16.

Type. Extend `appFont` with `width: Font.Width = .standard` (apply `.width(width)` to the font inside
`ScaledFont.body`), so everything still scales with Dynamic Type. Add these helpers next to `appFont`:
| Helper | Spec | Use |
|---|---|---|
| `.displayFont(_ size)` | `appFont(size, .heavy, mono: true, width: .expanded)`, tracking -0.3 | screen titles 28; stat numerals 28; finish hero 44; timer ring 40 |
| title | `appFont(24, .bold)` standard width | user-typed names (workout, exercise detail): they are long, never expanded |
| card title | `appFont(17, .semibold)` | exercise name in a card, section titles ("Templates" becomes 20 bold) |
| body | `appFont(15)` | |
| caption | `appFont(13)` textDim | |
| `.overline()` | `appFont(11, .semibold)`, tracking 0.8, `.textCase(.uppercase)`, textDim | column heads, month heads, stat labels, group heads |
| table number | `appFont(17, .semibold, mono: true)` | set rows (unchanged) |

Hero numerals: `lineLimit(1)`, `minimumScaleFactor(0.6)`, `.dynamicTypeSize(...DynamicTypeSize.accessibility2)`.
UNVERIFIED: that `.width(.expanded)` + `.monospacedDigit()` render together as expected; check one screenshot
first. If digits jump, drop `mono` on display text and give timer text a fixed frame width.

Icons: SF Symbols, one weight per size (semibold at 15-20 pt, medium at 24 pt), monochrome. Outline when idle,
`.fill` when selected. Drop decorative stock icons that add no meaning: the clock on template cards, clock and
weight icons on history cards, calendar/clock in the workout title block. Trophy stays (gold, PRs only).

Motion: press 0.12 s (exists, `pressEffect`); state change 0.2 s ease-out; cards and prompts
`spring(response: 0.3, dampingFraction: 0.85)`; Reduce Motion = opacity only.

Haptics (add a small `Haptics` enum in Theme.swift with prepared generators, all gated by `AppSettings.haptics`;
today `WorkoutSession.swift:355` makes a new generator per check and ignores the setting):
| Moment | Feedback |
|---|---|
| Start a workout (template card, Resume) | impact medium |
| Check a set / uncheck | impact rigid 0.8 / soft 0.5 |
| Keypad digit / Next / minus-plus | soft 0.4 / light / selection |
| Rest ends in foreground | notification success (exists, `WorkoutSession.swift:531`) |
| Finish | notification success |
| Destructive prompt appears | notification warning |
| Tab change, tab-strip change | selection |

### 1.2 Components (new files under `App/UI/`, then `xcodegen generate`; new files avoid clashing with the builder)

- **`ScreenHeader(title:, overline: String? = nil) { trailing }`**: HStack; title `displayFont(28)` with `.accessibilityAddTraits(.isHeader)`; padding h16, top 8, bottom 12. It is the first item inside each root ScrollView/List (it scrolls away; no sticky bar). Root screens add `.toolbar(.hidden, for: .navigationBar)`.
- **`HeaderIconButton(systemImage:, label:)`**: 40 pt circle, field fill, 17 semibold icon in text colour, 44 pt hit area, `.pressable`.
- **`EllipsisLabel`** (replaces the look of `ChipLabel`, Theme.swift:119): `ellipsis` 16 semibold, textDim, no fill, still used inside a 44x44 frame. One edit restyles every "..." in the app.
- **`PrimaryButtonStyle`** (Theme.swift:133): capsule, `minHeight` 40 -> **52** (still `minHeight`, so big text wraps). `.accent` and `.good` unchanged colours. `.tint` becomes neutral: text colour on field (flips "Add Exercises" with no call-site change). `.danger` (danger on dangerBg) is for prompt cards only. New `.plainDanger`: danger text, no fill, 44 pt high (page-level Cancel/Delete).
- **`GymTabBar`** + **`RootTabs`**: see Tonight T4.
- **`UnderlineTabs(selection:, items:)`**: equal-width text buttons, 44 pt high, `appFont(15, .semibold)`, selected text colour, idle textDim; a 2 pt x 24 pt white rounded bar under the selected one moved with `matchedGeometryEffect` (0.2 s); 1 pt cardBorder line under the row. Each button: `.accessibilityAddTraits(.isSelected)` when chosen, identifier `seg-<name>`.
- **`PillPicker`** (small choice inside a card: Gym days/Workouts, 3M/1Y/All): capsules 32 pt high (44 hit), 13 semibold; selected = text-colour fill with bg-colour text; idle = field fill with textDim text.
- **`PromptCard`** (the builder's cancel/discard prompt should match this so every prompt can reuse it): centred, max width 320, radius 24, card fill + `stroke`, padding 20; title `appFont(20, .bold)` centred; message 15 textDim centred; optional `insetField` text field; buttons stacked full width, 52 pt capsules, 8 pt apart: primary first (`.accent`, or `.danger` when the main action destroys something), other actions `.tint`, cancel last as a plain 44 pt text button. `scrim` behind; tap on scrim = cancel; scale 0.94 -> 1 with the spring; `.accessibilityAddTraits(.isModal)`, focus moves to the title; warning haptic for destructive ones.
- **`GymToggleStyle`**: 50x30 capsule; off = field with a 24 pt textDim knob; on = accent with a text-colour knob; 0.2 s spring; wrap with `.accessibilityRepresentation { Toggle(configuration) }` so VoiceOver and UI tests still see a switch.
- **`SearchField`**: 44 pt high, field fill, radius 12, magnifier in textDim, clear button, identifier `searchField` (lift `StartView.searchField`, StartView.swift:335).
- **`EmptyState(icon:, title:, message:, action:)`**: 56 pt field circle with a 24 pt textDim icon, title 17 semibold, message 15 textDim, optional `.tint` capsule button.
- **`SheetHeader(title:, onClose:, action:)`** (later): 56 pt row, title 17 semibold centred, xmark `HeaderIconButton` left, text action right in accent.
- All sheets: `.presentationCornerRadius(28)`, `.presentationBackground(Theme.bg)`.

### 1.3 Stock iOS elements in use today: keep or replace

| Element | Where | Verdict |
|---|---|---|
| `TabView` glass bar + `tabViewBottomAccessory` | RootView.swift:24-32, 77-88 | **Replace** (T4). Apple forum reports: hiding the system bar leaves the accessory behind and shows a white strip with Reduce Transparency, so do not hide it, drop `TabView`. |
| Large-title nav bars | StartView.swift:176, HistoryView.swift:105, ProfileView.swift:94, ExercisesView.swift:131 | **Replace** with `ScreenHeader` (T3) |
| Inline nav bars on pushed screens | WorkoutDetailView.swift:35-38, ExerciseDetailView.swift:55-57, HistoryView.swift:330, MeasureView.swift:22/111, CreditsView.swift:29 | **Keep** (back swipe). Add `.sharedBackgroundVisibility(.hidden)` to their toolbar items (as StartView.swift:195 does) and `.toolbarBackground(Theme.bg, for: .navigationBar)` |
| Sheet nav bars with Cancel/Save/Done | ActiveWorkoutView.swift:322-333, SetTable.swift:259/515, StartView.swift:603-610, ExercisePickerView.swift:67, TemplateEditorView.swift:69, ProfileSettingsView.swift:119, ExerciseEditView.swift:49, ExerciseMediaViews.swift:163, ExerciseVideoViews.swift:199, MeasureView.swift:210 | **Replace later** with `SheetHeader` (10+ UI-test selectors use `navigationBars.buttons["Save"/"Done"]`) |
| Segmented picker | HistoryView.swift:122, ExerciseDetailView.swift:38, ProfileView.swift:223/276, ExerciseChartsView.swift:28 | **Replace** (T5): first two -> `UnderlineTabs`, last three -> `PillPicker` |
| `.searchable` drawer | ExercisesView.swift:132, ExercisePickerView.swift:66, HistoryView.swift:189 | **Replace later** with `SearchField` (History is the builder's tonight) |
| System alerts (12) | ActiveWorkoutView.swift:110; SetTable.swift:83; StartView.swift:212/257; FinishSummaryView.swift:75; WorkoutDetailView.swift:40/45; ExercisesView.swift:151; ExerciseVideoViews.swift:80; ExerciseMediaViews.swift:254; WorkoutCard.swift:131; ProfileSettingsView.swift:130 | **Replace** with `PromptCard` (text-field kind for rename, name, machine settings, video link, DELETE). Info-only ones ("Saved as template") become a 2 s banner |
| `confirmationDialog` (14, shown as glass pop-overs) | ActiveWorkoutView.swift:99/106; SetTable.swift:107; StartView.swift:218/225/234/242/250; WorkoutDetailView.swift:105; WorkoutCard.swift:123; ExercisesView.swift:141; ExerciseMediaViews.swift:248; MeasureView.swift:124/216 | **Replace** with `PromptCard` |
| `Menu` | StartView.swift:408/548; ActiveWorkoutView.swift:208; SetTable.swift:188/346; PausedWorkoutCard.swift:43; WorkoutCard.swift:111; HistoryView.swift:139/145; ExercisesView.swift:204/211; ExerciseVideoViews.swift:114; TemplateEditorView.swift:100 | **Keep** (opens at the thumb, fastest). Restyle the labels only. Set-type menu (SetTable.swift:346) stays for good. Later: card "..." menus -> bottom action sheet |
| Popover | SetTable.swift:184 | Keep (content is already custom) |
| `List` | ActiveWorkoutView.swift:66, ExercisesView.swift:96, ExercisePickerView.swift:28, TemplateEditorView.swift:22, MeasureView.swift:12/82 | **Keep** `List` (swipe to delete, sticky headers, speed); rows and separators are drawn by us |
| `Form` | ProfileSettingsView.swift:37, ActiveWorkoutView.swift:312, WorkoutDetailView.swift:233, ExerciseEditView.swift:28, MeasureView.swift:192 | **Replace later** with ScrollView + card groups |
| `Toggle` | ProfileSettingsView.swift:44/45/49/50/91, ActiveWorkoutView.swift:315 | **Replace** style with `GymToggleStyle` (later, with Settings). StartView.swift:409 is inside a menu: keep |
| `Stepper` | ProfileSettingsView.swift:43 | **Replace** with `MinusPlusKey` (make it non-private, WorkoutKeypad.swift:166) |
| Menu-style `Picker` | ProfileSettingsView.swift:39 | **Replace**: row that opens `RestPickerSheet` |
| Wheel picker, `DatePicker` | SetTable.swift:514; ActiveWorkoutView.swift:314/316, WorkoutDetailView.swift:236/237, MeasureView.swift:201 | Keep (good one-handed, poor value to rebuild) |
| `ProgressView` bar | FirstLaunchImport.swift:68, ProfileSettingsView.swift:158 | Replace later: 6 pt accent capsule on field + `displayFont` percent |
| `ContentUnavailableView.search` | ExercisePickerView.swift:49 | Replace with `EmptyState` |
| `swipeActions`, `contextMenu`, `ShareLink`, `fileImporter`, `PhotosPicker` | SetTable.swift:127, ExercisesView.swift:176, others | Keep (system services, not looks) |

### 1.4 Per screen

**Start** (`App/Features/Start/StartView.swift`, `PausedWorkoutCard.swift`)
- Remove `.navigationTitle` + toolbar (176-196). Add `ScreenHeader("Start Workout", overline: today as "THU · DEC 10")` with the search `HeaderIconButton` (keep both accessibility labels).
- "Start an Empty Workout" (148): `.primary(.tint)`, label "Empty Workout" with a leading plus. Keep id `startEmpty`.
- `templatesHeader` (363): "Templates" 26 -> `appFont(20, .bold)`; "+ Template" (389) -> 36 pt field circle with plus (label "New template" kept); menu label -> `EllipsisLabel`.
- `groupHeader` (301): name + count in `.overline()`; chevron unchanged.
- `TemplateCard` (503): radius 20, padding 16; name 16 semibold; exercise line 13 textDim, `lineLimit(2)`; footer without the clock icon, 12 medium textDim; done today = `checkmark.circle.fill` in good + "Done today" 12 semibold good; menu label `EllipsisLabel`.
- Paused card: "Resume" becomes an `.accent` capsule inside the card (when a workout is paused, resuming is the main action on this screen).
- Prompts at 212-263 -> `PromptCard` (later item L1).

**Active workout** (`ActiveWorkoutView.swift`, `SetTable.swift`, `WorkoutKeypad.swift`, `WorkoutMiniBar.swift`)
- Header (125): timer button idle = 40 pt field circle; resting = accent capsule, 36 high, `appFont(17, .semibold, mono: true)`. Pause = 40 pt field circle. Finish = good capsule, still 78x36, modifiers still outside the `Button` (UI tests measure it, see comment at 178).
- Title block (204): top padding 40 -> 16; name `appFont(24, .bold)`; date and elapsed on ONE line "Dec 10 · 3:10" (15, textDim, elapsed mono), no icons. This frees one row above the keypad. The builder's live muscle diagram sits right-aligned in this block, 56 pt high, and must not push the first set row lower than it is today.
- Exercise card header (SetTable.swift:156): name in **text colour**, 17 semibold, followed by a 12 pt textDim `chevron.right`; both chips lose their blue fill (`EllipsisLabel`; `FocusMetricChip` strokes in textDim, no background).
- Column header (216): `.overline()`.
- Set row (300): row height stays 44; pills 72x34, radius 10; check box 36x34 (`SetColumns.check` 32 -> 36), radius 10. Completed row colours unchanged. Focus ring stays accent.
- Rest line, not running (435): number 13 semibold mono in textDim (good when taken), lines 1 pt cardBorder (goodLine when taken) instead of 3 pt blue. Running `RestBar` (465): unchanged colours, height 34. Result: the only blue in the card is the running rest.
- "+ Add Set (1:40)" (134): field capsule 36 high: "+ Add Set" in text colour and "· 1:40" in textDim.
- Footer (242): "Add Exercises" picks up the neutral `.tint`; "Cancel Workout" -> `.primary(.plainDanger)`.
- Keypad: digits 26 medium; side keys radius 12; add key haptics. Layout and sizes unchanged.
- Timer panel (193): inside the ring show the countdown in `displayFont(40)` with an overline "PAUSE"/"RESUME" under it; ring stroke 4 -> 6. Presets become field capsules.
- Mini bar: see T4.
- Later: "Rest Complete!" as a top banner with no dimming (the dim layer sits over the set rows for 2.5 s today).

**Finish summary** (`FinishSummaryView.swift`)
- Remove the star row (45-49), "Great Job!" (52) and the 110 pt gap (58). New top: overline "WORKOUT #1,374"; workout name 24 bold; one row of three stats, each a `displayFont(34)` number over an overline: duration, volume, sets.
- If `prCount > 0`: gold banner card (goldTint fill, trophy, "1 new record") above the PR list, and keep `FallingStars` in gold for that case only. No PR = no stars.
- Card, "Template updated" line, Done (`.accent` capsule) stay. Close and share buttons become `HeaderIconButton`s. The "Update Template" alert (75) -> `PromptCard`.
- Grep UITests for "Great Job" before removing it.

**History** (`HistoryView.swift`, `WorkoutCard.swift`, `HistoryCalendarView.swift`); builder owns these tonight, so apply after their fix lands
- `ScreenHeader("History")`; `UnderlineTabs` replaces `modePicker` (118) inside the same sticky inset; filter chips (`FilterChipLabel`, HistoryComponents.swift:59) neutral: field fill + text colour, active = text-colour fill with bg-colour text.
- Month header: `.overline()` (already close). Side margin 20 -> 16.
- `WorkoutCard`: radius 20; stats row without clock/weight icons ("10m · 5,100 lb", 13 mono textDim); trophy only when PRs > 0; menu `EllipsisLabel`. Later: two-line compact card (name + time; "4 sets · best 100 lb × 12" + "10m · 5,100 lb"), roughly doubling what fits on a screen.
- Calendar (later): workout day = 36 pt field circle, white semibold number, 4 pt good dot under it; today = 1.5 pt white ring; other days textDim; month and weekday labels `.overline()`.
- Weeks (later): each row gets seven 8 pt dots Mon-Sun (good = trained, `barIdle` = not) before the totals.

**Workout detail** (`WorkoutDetailView.swift`): system inline bar stays; name 24 bold; meta line without icons except the gold trophy; set-table head `.overline()`; "Perform Again" `.accent` capsule; "Delete Workout" `.plainDanger`; dialogs -> `PromptCard`. Edit form later.

**Exercises list** (`ExercisesView.swift`, `ExercisePickerView.swift`): `ScreenHeader("Exercises")` with a plus `HeaderIconButton` (label "New", id `newExercise`); `SearchField` later; category chip neutral; section heads `.overline()` on bg; rows: 44 pt thumbnail radius 10 (white tiles get `Theme.text` as background plus a black 8% overlay to cut glare; UNVERIFIED look), name 16 semibold, equipment 13 textDim, count 15 mono textDim, no chevron, 1 pt cardBorder separator inset 72.

**Exercise detail** (`ExerciseDetailView.swift`, `ExerciseChartsView.swift`, `ExerciseRecordsView.swift`): `UnderlineTabs` for About/History/Charts/Records; `PillPicker` for 3M/1Y/All; chart line 2 pt accent, no area fill, PR points gold; record values in `displayFont(28)` over overlines.

**Profile** (`ProfileView.swift`): `ScreenHeader("Profile")` with a gear `HeaderIconButton` (id `settingsButton`); "This week" numbers `displayFont(28)` (`CompareCell`, 412), labels `.overline()`; up = good, down = textDim (never red); per-week bars radius 4, accent when the goal was met, `barIdle` otherwise, goal line dashed textDim with an overline "GOAL 3"; `StatTile` (443): small textDim icon, `displayFont(28)` number, overline label; `PillPicker` at 223/276. Height/weight (builder): two stat tiles in the same style, tap opens a `PromptCard` with a number field.

**Settings** (`ProfileSettingsView.swift`, later): ScrollView of `cardStyle` groups with overline heads; rows 52 pt, 16 body, 1 pt cardBorder separators; `GymToggleStyle`; `MinusPlusKey` for the goal; "Default rest" row opens `RestPickerSheet`; "Delete all data" `.plainDanger` -> `PromptCard` with the DELETE field; `SheetHeader`.

**Prompt card**: as in 1.2. The builder's cancel/discard prompt is the first user; the other 25 sites follow (L1).

**Muscle diagrams** (`MuscleDiagramView.swift`, builder's Profile and workout diagrams): silhouette `muscleBase`, outline cardBorder 1 pt. Exercise About: primary accent, secondary `muscleSecondary`. Profile weekly: `heat1...heat4` by sets that week, with a four-swatch legend in overline text ("1+  5+  10+  15+"). Active workout: muscles of today's exercises start at `muscleSecondary` and step to accent as that exercise's sets get checked; no green (green stays "set done"). Always give VoiceOver a sentence ("This week: chest 12 sets, back 9 sets").

**Lock screen / Dynamic Island** (`Widgets/Shared/LiveActivityViews.swift`, later, needs a real phone)
- Lock screen while resting: row 1 = countdown `Text(timerInterval:)` at 34 heavy expanded in a FIXED-width frame (96, leading) + Skip accent capsule; row 2 = 6 pt `ProgressView(timerInterval:)`, accent on accentTint (keep the zero-length guard); row 3 = overline "NEXT" + "90 lb × 8 · set 3 of 4" 15 semibold. Drop the "GymLog" name row.
- Not resting: workout name 17 semibold + elapsed in display 22; "2 of 4 sets" overline; Done good capsule.
- Island compact: leading = small circular progress in accent, trailing = countdown as today; minimal = the ring.
- Rule from the handoff still holds: never `.fixedSize()` on a timer `Text` in these views.
- Use "×" not "x", and the same tokens in `WidgetViews.swift` and `Watch/WatchTheme.swift`.

### 1.5 Order of work

**Tonight (about 3 h 50; drop T7 then the timer-ring part of T6 if short)**
| # | Change | Files | Min |
|---|---|---|---|
| T1 | Tokens, radii, `appFont(width:)`, `displayFont`, `overline`, button style, `EllipsisLabel`, `Haptics` | Theme.swift | 25 |
| T2 | Blue diet: chips, exercise names, rest lines, "+ Template", filter chips, Empty Workout, Cancel Workout | StartView, SetTable, ActiveWorkoutView, HistoryComponents, PausedWorkoutCard | 35 |
| T3 | `ScreenHeader` on the 4 root screens, large titles off | new App/UI/ScreenHeader.swift + 4 root views | 35 |
| T4 | Custom tab bar + "now playing" workout bar (timebox 60; fallback = keep `TabView`, only change symbols) | RootView.swift, new App/UI/GymTabBar.swift, WorkoutMiniBar.swift | 60 |
| T5 | `UnderlineTabs` + `PillPicker` replace 5 segmented pickers | new App/UI/Tabs.swift + 4 views | 30 |
| T6 | Scoreboard numerals: finish summary, Profile stats, timer ring | FinishSummaryView, ProfileView, WorkoutKeypad | 35 |
| T7 | Haptics map | WorkoutSession, WorkoutKeypad, StartView | 15 |

T4 detail. `RootTabs` in RootView.swift replaces the `TabView` (24-32):
- A `ZStack` of the root screens the user has visited (`@State var visited: Set<AppTab> = [.start]`); each gets `.opacity(tab == selected ? 1 : 0)`, `.allowsHitTesting(tab == selected)`, `.accessibilityHidden(tab != selected)`. State and scroll position survive tab changes.
- `.safeAreaInset(edge: .bottom, spacing: 0)` holding a VStack: `WorkoutMiniBar` (when a workout is active and no summary shows), then `GymTabBar`. Put `.ignoresSafeArea(.keyboard, edges: .bottom)` on the container so the bar does not ride up over the keyboard (check the Start search field still works).
- `GymTabBar`: bg colour, 1 pt `stroke` line on top, 52 pt + bottom safe area, four equal slots in today's order (Profile, History, Start, Exercises). Icons 24 pt medium, no text: `person` / `calendar` / `plus` / `dumbbell`, `.fill` variant and text colour when selected, textDim when idle. Start slot: 56x36 capsule, accent with an onAccent plus when selected, accentTint with an accent plus when not. Tapping the current tab pops its stack to root (later). Accessibility: container `.accessibilityElement(children: .contain)` + `.isTabBar`; buttons labelled "Profile", "History", "Start Workout", "Exercises", `.isSelected`, ids `tab-profile` etc.
- `WorkoutMiniBar`: 56 pt high, card fill; a 2 pt line along its top edge: accent, width = rest progress (hidden when not resting); left = workout name 15 semibold; right = rest countdown `appFont(17, .semibold, mono: true)` in accent, or elapsed in textDim; `chevron.up` 12 pt textDim. Keep id `miniBar` and the label.
- Delete `WorkoutMiniBarAccessory` (77-88). The `.sheet` and `ToastOverlay` stay on the container.
- `WorkoutDebug.apply(... tab: $tab)` keeps working (same binding).

UI-test selectors that these changes break (update in the same commit):
`navigationBars["History"]` (Refine3Tests), `navigationBars.buttons["Settings"]` x2 and `["New"]` (OtherTabsTests),
`tabBars.firstMatch.frame.maxY` (WorkoutFlowTests; use `buttons["tab-start"]`), `segmentedControls.buttons[name]`
(OtherTabsTests, MediaTests; use `buttons["seg-<name>"]`). Later items also touch `searchFields.firstMatch` (9 uses),
`switches["Haptics"]`, `alerts.buttons[...]` (about 16 uses) and `navigationBars.buttons["Save"/"Done"]`.

**Later, in order of value for effort**
- L1 `PromptCard` on the remaining 25 alert/dialog sites (about 45 min once the builder's card exists).
- L2 History: compact card, calendar and weeks restyle (after the builder's History fix).
- L3 Settings rebuilt without `Form` (toggle style, goal stepper, rest row, `SheetHeader`).
- L4 `SearchField` replaces `.searchable` in Exercises, the picker and History.
- L5 Rest-complete banner instead of the dimming card.
- L6 `SheetHeader` on all sheets.
- L7 Live Activity, Dynamic Island, widgets, watch tokens (needs the real phone).
- L8 Empty states and the import progress screen.
- L9 Bottom action sheet for card "..." menus; thumbnail treatment.
- L10 Template card shows last top set ("4 sets · 100 lb × 12") from the template's own values (small product change: ask first).

Before/after proof for every item: same simulator screens as `polish2-after-*`, plus one accessibility-XL shot of Start,
active workout and Profile, plus VoiceOver labels unchanged (`accessibilityIdentifier`s must not change except the list above).

## 2. Shaky areas (ranked by harm)

"Confirmed" = the code path is there when read; "suspected" = I believe it goes wrong but did not reproduce it
(no simulator in this pass, and `swift test` was not run).

**S1. A store that fails to open kills the app at every launch, and there is no backup.**
`App/GymLogApp.swift:12` (`fatalError`), `Packages/GymCore/Sources/GymCore/GymStore.swift:16-26`. After he cancels
Strong, the one SQLite file in the App Group is the only copy; SPEC lists iCloud backup as "later". Model changes
keep landing (ids, pauses, profile fields), and one failed upgrade = crash loop with no way to get data out.
The CSV export (ProfileSettingsView.swift:252) leaves out templates, measurements, machine notes and photos.
Crash path confirmed; a failed upgrade is only suspected. Smallest fix: (a) on launch, when the build number
changed, copy `GymLog.store`, `-wal`, `-shm` to `Backups/<build>/` in the App Group, keep the last 3; (b) replace
`fatalError` with a recovery screen: the error text, Retry, and a ShareLink to the store file and newest backup.
Test: unit test for `StoreBackup` (one copy per build, prunes to 3); UI test with a launch flag that writes garbage
over the test store and expects the recovery screen, not a crash.

**S2. Failed saves are invisible in the shipped app.**
`App/Session/WorkoutSession.swift:601-604`: `assertionFailure` does nothing in a release build, so a failed save
mid-workout shows no sign. Same for `try? context.save()` at TemplateEditorView.swift:137/156/163/168,
HistoryComponents.swift:143/162, SetTable.swift:88, MeasureView.swift:128/218/236,
ExerciseMediaViews.swift:257/330/385, ExerciseVideoViews.swift:139, ExercisesView.swift:145, and
`try? Stats.recomputePRs` at WorkoutSession.swift:408 (PR badges silently stale). Confirmed. Smallest fix: one
helper `context.saveOrReport()` that logs and sets `session.saveError`, shown as a red banner that stays
("Couldn't save. Keep the app open."); use it at every site. Test: session on a container opened with
`allowsSave: false`, check a set, expect `saveError != nil`.

**S3. Missing App Group falls back silently to a private folder.**
`GymStore.swift:13, 20-24`. The first phone build is when the App Group gets registered (HANDOFF "Installing").
If it is not in the profile, the app still works but stores data where widgets and lock-screen buttons cannot
see it; once fixed, the app opens an empty shared store, re-imports the CSV, and anything logged in between is
stranded. Fallback confirmed; whether it will happen is unknown. Smallest fix: in the app target treat a nil
group folder as an error screen ("App Group missing, reinstall from Xcode"); keep the fallback for `inMemory`
tests only. Test: unit test that `GymStore.storeURL(group: nil)` throws.

**S4. Notification permission is asked at the first set check, and a "no" is never mentioned again.**
`App/Session/RestTimerController.swift:66-71`, `Widgets/Shared/WorkoutActivity.swift:122-131`. On the real phone
the system prompt appears mid-set; if dismissed with Don't Allow, rest alerts never fire and nothing says why.
Confirmed by reading; phone behaviour not seen. Smallest fix: ask from the "Imported 1,349 workouts" screen (or
first Start appearance) with one line of explanation; in `TimerPanel` show a "Rest alerts are off" chip that
opens Settings when the status is denied. Test: unit test for a pure status-to-chip mapping; one manual phone check.

**S5. Every keypad tap does a full save, a Live Activity refresh and a watch push.**
`WorkoutKeypad.swift:126-134` -> `WorkoutSession.swift:276-284, 601-604` -> `RestTimerController.swift:35-41, 87-95`
(new context, `QuickSet.progress`, uncached history lookup at `SystemQuickSet.swift:65-91`) and
`PhoneWatchBridge.swift:36-77` (fetch all templates, encode, send). Typing "102.5" = 5 of each, and each one
changes the "next set" text on the lock screen. Path confirmed; visible lag suspected, not measured (the
verifier measured the history lookup at about 12 ms). Smallest fix: `setWeight/setReps(..., commit: false)` from
the keypad, one save when focus moves (Next, Done, hide, check). Test: counting `RestTimerController` plus a
`ModelContext.didSave` counter: three digits = 0 saves, focus change = 1.

**S6. "Delete all data" leaves deleted objects on screen.**
`ProfileSettingsView.swift:273-284`, `DataReset.swift:9-16`. Only the active workout is cancelled; the deletes
are batch deletes, which do not mark loaded objects as deleted, so History/Start/Profile lists, an open workout
detail (`WorkoutDetailView.swift:25` guard will not fire), `session.presentedSummary` and `previousCache` can
still point at removed rows. Suspected crash or ghost rows; not reproduced. Smallest fix: after `deleteAll`,
call a new `session.resetAfterWipe()` and bump an id on the root tab container so every tab rebuilds. Test: UI:
open a workout detail, Settings, delete all, go back: empty History, no crash.

**S7. History editor refuses a workout that has a set of 1,000 lb or more.**
`WorkoutDetailView.swift:223` fills the field with `Fmt.weight` ("1,000"); `ValueLimits.swift:23` then runs
`Double("1,000")`, gets nil and blocks Save with "Weight must be 0 to 2,000 lb" on a row he did not touch.
Confirmed by reading (grouping inferred from "5,100 lb" on cards and the comma-stripping workaround at
MeasureView.swift:184). Smallest fix: build the draft with `Fmt.plain`. Test:
`editError(weight: Fmt.plain(1000), reps: "5") == nil`, plus a draft round trip for 1000 and 92.5.

**S8. "Set end time" is forgotten if the app restarts.**
`WorkoutSession.swift:44` (in memory only), set at `ActiveWorkoutView.swift:329`. Kill or relaunch before
Finish and the workout ends "now" instead. Confirmed. Smallest fix: keep it in app-group defaults keyed by the
workout id, cleared on finish/cancel/pause. Test: set a planned end, build a new session, finish, expect that end.

**S9. Rest taken is wrong after pausing the rest timer.**
`WorkoutSession.swift:589-592`, `SystemQuickSet.swift:102-105` use `startedAt = endsAt - total`
(`RestTimer.swift:57`), but `endsAt` is "meaningless while paused" (`RestTimer.swift:5`) and moves on resume.
Paused seconds drop out; checking a set while paused records nonsense. Confirmed; harm is stats only. Smallest
fix: store `startedAt` in `RestTimerState` (optional, so old saved timers still decode). Test: 90 s rest, pause
at 30 for 60, resume, skip 10 later: taken = 100.

**S10. A missing bundled CSV gives an empty app with no message.**
`App/Session/FirstLaunchImport.swift:18-23`: "already imported", "file missing" and "file unreadable" share one
guard and all just seed the exercise list. Confirmed; only bites if the resource is left out of the phone build.
Smallest fix: split the guard, set `error` for the last two. Test: unit test with a nil URL expects `error`.

Read and found nothing new beyond the five verifier rounds: rest-timer relaunch and lock-screen races
(`WorkoutSession.swift:57-93, 506-533`), pause/resume call sites, importer matching and resume after a kill
(`StrongCSV.swift:160-265`), watch command replay rules (`WatchStore.swift`, `PhoneWatchBridge.swift:82-102`).

## 3. Not determined

- Anything visual: no simulator in this pass. Three specs are marked UNVERIFIED (expanded + monospaced digits, keyboard behaviour with the custom tab bar, thumbnail dimming).
- Whether XCUITest reports a view with the `.isTabBar` trait as `tabBars`; the brief uses plain button ids instead.
- `TemplateMerge.swift`, `WorkoutPause.swift`, `WatchSync.swift` bodies, `ProfileView.swift`, `ExercisesView.swift`, `MuscleDiagramView.swift`, `WidgetViews.swift` were mapped by search, not read line by line. `ProfileView.swift` has 37 `.font(` calls that may not scale with text size.
- `swift test` was not run (builder mid-edit). Real-phone items in HANDOFF "Not verified" are still open.
- Reddit not checked. How the named big apps look today is from general knowledge; the one comparison search returned only vendor pages.

Sources: Apple Developer Forums on the iOS 26 tab bar and bottom accessory:
https://developer.apple.com/forums/thread/795786 , https://developer.apple.com/forums/thread/803404 ,
https://developer.apple.com/forums/thread/803428 , https://developer.apple.com/forums/thread/806373
