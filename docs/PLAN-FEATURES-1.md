# GymLog: plan for visits, progression hints, PR moments (research, 2026-12-11)

Read-only research. Numbers: `data/strong_workouts.csv` (1,349 workouts, 5,802 sets, 310 gym days, 2024-03-25 to
2026-12-09), analysed locally with `/private/tmp/claude-501/s/827152192193/scratchpad/a1.py` to `a7.py`.
"Sourced" = I read it on the linked page. "Snippet" = search-result summary only. "Inference" = my reasoning.

## Short version
- All three ship with NO database change. Nothing new is stored; everything is worked out from workouts already
  saved. That matters: a store upgrade has never been tested on the real phone (HANDOFF "Not verified").
- Much exists already (day headers, day muscle strip, average visit, four charts, PR flags): this is joining up.
- Order: (A) visits in History, (B) PR moments, (C) "Next exercise" finish flow, (D) hints, (E) chart. Only C needs A.

## Decisions that are Johnny's (ask one at a time, default first)
1. History look. **A (default): one card per gym visit**, one short line per exercise; 310 cards instead of 1,349.
   B: keep today's separate cards under a day line; visits then only show after Finish.
2. After Finish. **A (default): a "Next exercise" screen**: this exercise's result, the visit so far, three one-tap
   suggestions, "End visit". B: keep today's summary every time; the visit summary lives in History only.
3. When the app says "go heavier". **A (default): learned per exercise from your history** (10 reps on Chest Press,
   12 on Leg Extension, 15 on Hip Adductor). B: 12 reps on everything. C: you set a range per exercise yourself.
4. How loud a record is mid-workout. **A (default): gold row, one short banner and a buzz, only for a new best
   est. 1RM or heaviest weight** (about 1 visit in 4). B: gold row only. C: a banner for every record type, like
   Hevy (about 1 visit in 2).

## Feature 1: gym visits

### What exists today (all by calendar day, all derived, none stored)
- `Stats.gymDays` (`Packages/GymCore/Sources/GymCore/Stats.swift:149`); History groups by day in the view
  (`App/Features/History/HistoryView.swift:70`), header + figures (`App/Features/History/WorkoutCard.swift:7`), a day
  screen from the Calendar; Profile "Average visit" (`ProfileMetrics.swift:122`); the workout muscle strip covers the
  day (`MuscleCoverage.swift:145`).
- Two mismatches to fix on the way: the History day header shows the SUM of workout timers
  (`HistoryWeeks.swift:63`, median 46 min) while Profile shows door to door (median 54 min); Start's "Today" strip
  uses workouts that ENDED today (`StartView.swift:81`), History the day they STARTED.

### Data rule: a chain with a 90-minute gap
Sort workouts by start. A workout joins the current visit if it starts within 90 minutes of the latest end so far in
that visit; otherwise it starts a new visit. The visit is filed under the local day its first workout started.
- Gaps between one workout's end and the next start on the same day (1,039 pairs): 453 under 2 min, 528 at 2-5 min,
  50 at 5-10, 5 at 10-20, 3 at 20-26. Largest ever 26 min; 94% under 5 min.
- Smallest gap between two different days: 20.6 hours. Nothing lies between 26 min and 20.6 h, so any threshold
  from 30 min to 20 h gives the same answer: 310 visits = his 310 calendar days. 90 min leaves 3x room over the worst
  real gap and still splits a morning + evening double.
- Edge cases in his data: 0 days with two visits, 0 workouts crossing midnight (starts are 1 PM to 8 PM in the
  export's local time, 82% between 5 and 7 PM), 0 overlaps. 5 visits run over 2 hours (121-236 min) because one
  workout's timer ran 78-211 min (probably left running; cannot tell). They stay as recorded.
- Visit size: 4 exercises (141 visits), 5 (112), 3 (31), 6 (18), 2 (4), 1 (2), 7 (2). Median door to door 54 min,
  about 8 of it walking and setup between machines.
- Why not plain "same calendar day": identical on all 310 of his days, and the gap rule also gets right the two
  cases a day rule gets wrong (a visit crossing midnight, two visits in a day). It compares real elapsed time, so
  clock changes and travel cannot split or merge a visit; only the day label uses the phone's time zone, as now.
  "Gym days" and the weekly streak keep their calendar-day meaning, so no Profile number changes.
- Paused workouts: a workout ends at its real end time, unless it sat paused longer than 90 minutes; then it counts
  as ending at start + time actually trained, so one paused Tuesday and finished Thursday cannot glue three days
  together. The unfinished workout belongs to the live "current visit" only, never to History.

### Screens
1. **History list** (decision 1): one card per visit. Top line "Tue, Nov 24 · 52 min · 9,340 lb · 16 sets", a trophy
   count only if there was a record, the small front/back figures (already built). Then a line per exercise: name,
   "4 sets", best set "100 × 8", small trophy if a record. Tap a line = that workout, tap the top = the visit screen.
   Header "Visit #311" replaces "Workout #1,374"; day header and Profile both show door-to-door time.
   Edit / Save as template / Delete stay per line. Search and filters keep matching lines inside their visit card.
2. **Visit screen** (the existing day screen, upgraded): door-to-door time, sets, volume, large muscle diagram,
   records, exercise list, and "Your average visit: 54 min".
3. **After Finish** (decision 2): (a) this exercise: sets, volume, record banner if any; (b) "This visit: 3
   exercises · 38 min · 6,120 lb" with the muscle figure; (c) "Next": three template chips (one tap starts it) and
   "All templates"; (d) "End visit" opens the visit summary (stars only if the visit had a record). "End visit"
   stores nothing; if he just closes the app the visit ends by the 90-minute rule.
   Suggestions = what he most often did next after this exercise, minus what is done today. Measured on his history:
   first guess right 28%, in the top three 55% (959 cases). Hence three chips, not one "Next: X" button.

### GymCore: new file `Visits.swift` (no model change)
`struct Visit` (workouts, start, end, day, door-to-door time, timer time, volume, sets, PR count);
`Visits.group(_:gap:calendar:)` for History; `Visits.current(for:among:now:)` for the live visit;
`Visits.nextSuggestions(after:visit:history:templates:limit:)`. `averageVisit` and `daySummary` switch to it;
`Stats.gymDays` stays for streaks and weeks.
Unit tests:
- His real export groups into exactly 310 visits, one per calendar day. Empty list; single workout.
- Gap of exactly 90:00 joins, 90:01 splits. Two visits in a day (7 AM, 6 PM): 2 visits, still 1 gym day. Crossing
  midnight (11:40 PM then 12:20 AM): 1 visit, filed under the start day.
- Clock change: a visit across the fall-back hour and across the spring-forward hour stays one; grouping is identical
  under two different time zones (only the day label differs).
- Paused 20 min inside a visit while another exercise is done: 1 visit, correct door-to-door time. Paused Tuesday,
  finished Thursday: three days stay three visits. Unfinished workouts: not in History visits, present in `current`.
- Edited history: moving a start time moves the workout to the right visit; deleting the middle workout splits the
  visit only if the remaining gap exceeds 90 min; grouping twice gives the same result; a 211-minute workout is
  reported as is, never negative; suggestions never repeat an exercise done this visit.
Schema: none. Risks: UI tests that look for `historyCard` need updating (53 UI tests today); taller cards may scroll
differently (measure with the existing `-gymlogFrameStats` counter; fewer cards should help, inference); chips are
right only about half the time, so "All templates" must be one tap. Size: logic about 150 lines + 14 tests; History
card and visit screen about 250 lines; finish flow about 250. Two to three builder sessions.

## Feature 2: progression hints

### How the big apps do it
- **Double progression** is the standard: keep the weight, add reps up to the top of a rep range, then add weight.
  Boostcamp's auto progression does this for rep-range sets, "until every set reaches the top" (snippet:
  https://www.boostcamp.app/features/auto-progression). RippedBody lets the FIRST set decide; later sets falling
  below the range "are still doing their job" (sourced: https://rippedbody.com/progression/).
- **Alpha Progression** (paid): a weight and rep target per working set from past workouts and today's earlier sets;
  only weights the gym really has; if the next weight is too big a jump it asks for more reps first; can go DOWN
  after a bad day; no hint the first time on an exercise; RPE/RIR optional (sourced:
  https://alphaprogression.com/en/blog/alpha-progression-guide). The exact maths is not published.
- **Fitbod**: adjusts from recent sessions; lowers targets after a layoff (snippet: https://help.fitbod.me/hc/en-us/articles/360004429814).
- **Hevy**: free app is a notebook; suggestions only in paid Hevy Trainer. r/Hevy shows what goes wrong (sourced):
  "the numbers made no sense... If it came with an explanation I might have stuck with it"; 115 suggested after
  135 × 6 three times; a typo in an old workout gave a wild target; a rep range silently logs its LOW end on tick.
  https://reddit.com/r/Hevy/comments/1wnbplo/ · /1vemqfo/ · /1ydzc59/ · /1yh1q2z/
- **Strong**: none. Takeaways (inference): say why in the hint, never suggest less than he just did, never guess
  without history, never write a target into the set for him.

### What his export says
- He never marks warm-ups (0 of 5,802 sets) and never logs RPE. He ramps instead: in 45% of workouts in the last 12
  months set 1 is lighter than the heaviest set (80 × 11, 90 × 9, 100 × 8, 100 × 6). Only 40% use one weight all through.
- So "same set number as last time" compares different weights 44% of the time. Matching by WEIGHT ("the last time
  you did your 2nd set at 90 lb") finds a match for 84% of sets (last 5 sessions, 60 days).
- Against that number he did better 33% of the time, the same 33%, worse 34%: "one more rep than last time at this
  weight" is a real target he hits about one time in three.
- Before he raised his top weight, his best at the old weight was usually 10 reps (78 times) or 12 (88), sometimes
  15 (29). "Go heavier at 12" would show in 35% of sessions; at 10, in 78% (too often). Ranges differ by machine:
  Chest Press 4-10 reps, Hack Squat 5-9, Leg Extension 9-12, Hip Adductor 10-15.
- His real steps are not the app's default +5 lb (`Models.swift:51`, increment empty for all): usual jump 10 lb on
  Leg Extension, Chest Press, Preacher Curl, both Triceps machines; 15 lb on Lat Pulldown, Seated Row, Hip Adductor
  and Abductor (15-lb plates + a 5-lb add-on: 55, 60, 70, 75, 85, 90, 100); 20+ on Hack Squat and Leg Press. One-off
  weights (77.5, 78, 82, 107, 122; notes say "Other machine") should not count.
- Breaks: he repeats an exercise every 8 days (median). A 21+ day gap happens 137 times in 1,328 (10%); after one his
  top weight went down 39 times, stayed 75, went up 23.

### The one rule: "beat last time at this weight"
For the next unticked set, take the weight in the row (typed, else the grey placeholder):
1. Find the most recent finished session (last 5, within 60 days) with the same-numbered set AT THAT WEIGHT (1st
   set at 90, 2nd set at 90...). Its reps = "last".
2. last below the exercise's top: **"90 lb: 8 last time. Aim for 9."**
3. last at or above the top: **"90 lb: 12 last time. Try 100."** Next weight = the next step on HIS ladder (weights
   used 3+ times on that exercise); +5 only above the ladder.
4. Back after 21+ days: **"Back after 4 weeks: match 8."** Never "go heavier" on the first session back.
5. No match (first time on the exercise, a weight never used, nothing in 60 days): no hint at all.
6. Never a lower weight, never more than +1 rep, never changes what gets logged. Sets typed as warm-ups neither get
   a hint nor count as history. Assisted pull-ups get rep hints only.
7. The top (decision 3 default): the reps he reaches on his best tenth of sets for that exercise in the last 12
   months, kept between 8 and 15: Chest Press 10, Shoulder Press 10, Hack Squat 9, Pull Up 8, Leg Extension 12, Lat
   Pulldown 12, Hip Adductor 15. No input from him.
Inputs the app lacks, covered without the database: rep range (learned; an override would live in app settings);
stack steps (his ladder); RPE (unused). Left/right sets (cable Lateral Raise, odd = left) line up by set number.

### Where it shows
One dim line under the exercise name, where "Machine settings" already sits (`SetTable.swift:176`), for the NEXT set
only; it follows ticks and typed weights. The same words replace "Next: 90 lb × 8 (set 3 of 4)" in the rest-complete
toast, lock screen and watch (`WorkoutSession.swift:577`). Nothing is added to set rows; Previous and the
placeholders stay as they are. One Settings switch turns hints off.

### GymCore: new file `Progression.swift` (plain values in, a hint out)
`Progression.hint(weight:setNumberAtWeight:history:top:ladder:now:)` returns aim / heavier / match / none, plus
`ladder(history)` and `topReps(history)`.
Unit tests: first-ever exercise and never-used weight give none; ramp sets match by weight not position; top reached
gives the next ladder step (85 -> 90 on his Lat Pulldown) and +5 only past the top rung; a weight used once (78) is
not a rung; a 21+ day break gives "match", never "heavier"; nothing within 60 days gives none; warm-ups ignored on
both sides; unfinished, paused and the active workout never count as "last time"; editing or deleting the last
session falls back to the one before; assisted never gets "heavier"; 0-lb sets (22 in his data) work; midnight and
time zone make no difference (ordered by real time). One replay test over his export: a hint exists for at least
80% of sets and the target is met 25-45% of the time.
Schema: none. Risks: he changes weights a lot, so the hint must follow what he types; the ladder is inferred from
weights used, not read off the machines; no streaks or "missed target" messages, ever. Size: about 150 lines + 15
tests, about 80 lines of screen code. One to two sessions, then a verifier pass that tries to make it give bad advice.

## Feature 3: PR moments and estimated 1RM

### What GymCore already has (reuse)
- Four flags per set: heaviest weight, best est. 1RM, biggest single set (weight × reps), most reps at that exact
  weight (`Stats.swift:86`); must strictly beat everything earlier. Recomputed on finish
  (`WorkoutSession.swift:426`), after history edits and deletes (`HistoryComponents.swift:136`) and after import.
- Est. 1RM = Brzycki, weight × 36 / (37 - reps), sets over 12 reps ignored (`Stats.swift:26`).
- All-time bests (`Stats.records(for:)`), chart points (`HistoryStats.swift:41`), four charts (`ExerciseChartsView.swift:34`),
  Records tab, "Recent PRs". Missing: the moment of the tick, a filter for hollow records, a readable trend.

### What apps celebrate
Hevy shows a banner when a set is ticked for best 1RM, heaviest weight, set volume, most reps or duration, with an
off switch (sourced: https://www.hevyapp.com/features/live-pr/). Its help centre adds session-volume records, keeps
"best weight for N reps" as quieter set records with no banner, and shows nothing when there is no earlier value to
beat (snippet; those pages returned 403 to me). Strong: a Records tab and the finish stars GymLog already copies.

### How often each definition fires for him (first session of an exercise left out)
| Definition | per exercise done | visits with one, last 12 mo | last 6 mo |
|---|---|---|---|
| All four flags (today) | 11-17% | 42% | 59% |
| Est. 1RM or heaviest weight | 6-8% | 23% | 30% |
| Those + most reps at a weight used in 2+ earlier sessions | 9-13% | 32% | 46% |
| Est. 1RM only | 5-8% | 18% | 29% |
"Most reps at this weight" is the noisy one: 68 of the last 12 months' 69 record sets carry it, and 167 of his 321
rep records ever were just the first time he used that weight. A first-ever exercise sets all four on set 1.

### Recommended design
- **Gold (the moment):** new best est. 1RM or heaviest weight. On the tick: the row's check turns gold with a small
  trophy, a distinct buzz, and the existing toast slot shows for 2.5 s "New best: 100 lb × 9 · est. 1RM 129 (+3)".
  One banner per exercise per workout; later gold sets only turn their row gold. Unticking removes it.
- **Quiet:** most reps at a weight used in 2+ earlier sessions: small gold trophy on the row, no banner.
- **Not celebrated:** single-set volume (stays on the Records tab), first-time-at-a-weight rep records, and the whole
  first session of a new exercise (one line: "First time: baseline saved").
- Finish/visit stars and History trophy counts use gold + quiet (about 1 visit in 3) instead of all four.
- No full-screen animation mid-workout. Respect Reduce Motion and the Haptics setting.

### Formula
Keep Brzycki with the 12-rep cap: flags, Records and charts already use it, and the SPEC says it matches Strong (not
confirmed from a primary source). Epley is weight × (1 + reps/30). Both give the same number at 10 reps; below 10
Epley is slightly higher; above 10 Brzycki climbs faster (15 reps: 1.64× vs 1.5×). Limits: neither came from a study;
research finds estimates better under 10 reps and from a 5-rep load than from 10 or 20, and off by 10% or more at
times (Reynolds 2006 https://www.unm.edu/~rrobergs/478RMStrengthPrediction.pdf; Mayhew 2008
https://pubmed.ncbi.nlm.nih.gov/18714230/; snippets, not read in full). On machines it is not a true one-rep max and
changes between machines. Treat it as a strength score for the trend. 7.7% of his sets (449) are over 12 reps and
get no estimate; Hip Adductor has none in 23 of 93 sessions.

### Strength-over-time chart (upgrade the existing Charts tab, no new screen)
- One "Strength (est. 1RM)" chart first; the other three folded below. His est. 1RM jumps 7-17 lb between sessions
  (Leg Extension ±17, Chest Press ±10), so: faint dot per session, a smooth line (middle of the last 5 sessions), gold
  dots at all-time bests, a dashed line at the best. Headline "140 lb · up 43 since Mar 2024" (his Leg Extension:
  first five sessions average 97, last five 140, peak 148). Sessions with only 13+ rep sets are skipped, with a note.

### GymCore: new file `PRMoments.swift`
`PRMoments.check(set, before:sessionsAtWeight:isFirstSession:assisted:)` returns gold and quiet kinds; `before` =
`Stats.records(for:)` plus sets already ticked in this workout. `Stats.flagPRs` calls the same comparison, so there
is one definition. `SessionPoint` gains `isRecord`; a `trend` helper draws the smooth line.
Unit tests: live result equals the saved flags after finish (replayed over his whole export); ties are not records;
warm-ups ignored; a 13+ rep set can be a weight record but not a 1RM record; assisted gets rep records only; first
session gives no gold; first time at a weight gives no quiet record; a set in a paused, unfinished workout is not
"the record to beat" until that workout is finished; editing an old record down, or deleting the workout that held
it, makes the next best set the record after the existing recompute; untick then tick gives the same answer once;
midnight and time zone make no difference. One replay test: gold fires in 4-10% of exercise sessions over the last
12 months (today 6%).
Schema: none (the four flags exist; gold/quiet is worked out when shown). Risks: two meanings of "PR count" unless
every place switches together (History card, Recent PRs, finish, widget); the toast slot is shared with "Rest
complete", so queue them, record first. Size: about 100 lines + 12 tests, about 120 lines of screen code, chart
about 120. One to two sessions. It is detection code, so it gets a separate verifier.

## Build order
| Step | What | Ships alone? | Needs |
|---|---|---|---|
| A | `Visits.swift` + tests, History visit cards, visit screen, door-to-door fix | yes | decision 1 |
| B | `PRMoments.swift` + tests, gold row + toast, filtered counts | yes | decision 4 |
| C | "Next exercise" finish screen + visit summary | no | A, decision 2 (shows B's records) |
| D | `Progression.swift` + tests, hint line, next-set text | yes | decision 3 |
| E | Strength chart upgrade | yes | B's `isRecord` |
The three GymCore files are new with no model change, so they can be built and tested now. Screen work on History,
the finish summary and the set table should wait for the fonts/tab-bar builder (uncommitted edits there right now).

## Could not determine
- Hevy's help-centre articles (403); which 1RM formula Hevy and Strong really use; Alpha Progression's and Fitbod's
  actual maths. Reddit: r/Hevy read (3 threads, 1 post); r/strongapp search gave one unrelated post; r/weightroom not checked.
- His machines' real stack steps (inferred from weights used); whether the five 78-211 min workouts were forgotten timers.
- Scrolling with visit cards and anything on a real iPhone (nothing was built or run); a smarter "next exercise"
  guess, e.g. by body part; whether 13+ rep sets should get a chart estimate (Hip Adductor loses a quarter of its points).
