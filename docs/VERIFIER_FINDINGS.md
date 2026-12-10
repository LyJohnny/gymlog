# Verifier findings (2026-12-10, round 1)

Probes: `/private/tmp/claude-501/s/827152192193/scratchpad/verifier/` (temporary). Status column is updated as fixes land.

| # | Sev | Finding | Where | Fix | Status |
|---|---|---|---|---|---|
| 1 | P1 | Interrupted first-launch import is never finished: a kill at workout 600 leaves >0 workouts, the next launch sets `bundledImportDone`, ~750 workouts never import and the PR pass never runs | `App/Session/FirstLaunchImport.swift:19-21`, `StrongCSV.swift:191-194` | Set the flag only after a successful import; re-run (idempotent) whenever the flag is missing; drop the "count > 0" guess | fixed (core-fix): `BundledImport` flag only after import + PR pass; re-runs while missing. Test `row1_interruptedFirstImportFinishesOnRelaunch` |
| 2 | P1 | One bad day overwrites the template: start 4-set template, check 1 set, "Finish it and start new" -> template rewritten to 1 set, silently (`present:false`). Nearly every finish rewrites the template | `WorkoutSession.swift:362-364, 391-404`, `StartView.swift:153` | Never auto-shrink: auto-update only values of sets that were completed, keep the template's other sets and set count; adding sets beyond the template may grow it | fixed (ui-test, 2e1c539): auto-update copies only completed sets' values onto matching template sets, grows only for extra completed sets, never on "Finish it and start new"; UI test testTemplateNeverShrinks |
| 3 | P1 | Lock-screen Done can wipe the new rest timer: app's end-of-rest watcher wakes holding the old timer, calls `setTimer(nil)`, removing the new timer + its notification and overwriting `restTakenSeconds` | `WorkoutSession.swift:463-483`, `Widgets/Shared/WorkoutActivity.swift:179-194` | In `restDidComplete`, bail if `RestTimerStore().load() != watched` | fixed (ui-test, 2e1c539): restDidComplete bails (and reloads) when the stored timer is not the one it watched |
| 4 | P2 | Importer crashes on reps `1e20`/`inf` (`Int(Double)` traps) | `StrongCSV.swift:221,228` | `Int(exactly:)` + range checks | fixed (core-fix): range check before `Int(...)`. Test `row4_hugeOrNonFiniteRepsDoNotCrash` |
| 5 | P2 | Re-import duplicates: match is exact start + name. Rename or TZ change duplicates; app-made workouts have fractional seconds so re-importing our own export adds them; renamed exercise -> duplicate exercise/template; deleted templates come back | `StrongCSV.swift:167-169` | Compare starts rounded to whole seconds; store whole-second starts for new workouts; only build templates on the first import (or when workouts were actually added for that name) | fixed (core-fix): match on start second only; renamed exercises reused by identity; templates only for names new to the store; TZ drift documented, not solved. Needs lead: `Workout.wholeSecond(now)` in WorkoutSession starts. Tests `row5_*` |
| 6 | P2 | Watch `finish`/`skipRest`/`adjustRest` not tied to a workout/timer: a queued Finish delivered later finishes (or discards) a different workout | `PhoneWatchBridge.handle`, `WatchSync.swift:229` | Commands carry workout id / timer set id; ignore on mismatch | fixed (core-fix): commands carry workout id (+ rest set id); phone and watch reducer ignore mismatches. Tests `commandsForAnotherWorkoutOrTimerAreIgnored`, `phoneSideMatchCheck` |
| 7 | P2 | No value guards at ingest: negative weight/reps/rest/duration stored, 99999x100000 becomes an unbeatable PR, empty exercise name creates an empty workout; history editor accepts "-5", "1e9" | `StrongCSV.swift:224-231`, `WorkoutDetailView.swift:296-297` | Store nil outside plausible ranges (weight 0...2000, reps 0...1000, rest 0...3600, duration >= 0); skip rows with no exercise name | fixed (core-fix): `ValueLimits` at ingest (nil / rest 0), empty-name rows skipped + counted (`skippedRows`), history editor rejects. Tests `row7_*` |
| 8 | P2 | Same exercise twice in one workout merges on import/export; a DST-gap timestamp aborts the whole import; pause + adjust to 0 leaves the timer stuck at 0:00; round trip loses up to 59 s of duration | `StrongCSV.swift:98,111,179`, `RestTimer.swift:75`, `WorkoutSession.swift:465` | Handle each | importer/export fixed (core-fix): repeated exercise stays separate entries, DST-gap time -> next valid time; duration left as "Xh Ym" (Strong never writes seconds with minutes). Timer part: other agent Timer part fixed (ui-test, 2e1c539): adjusting to 0 (paused or running) ends the rest. |
| 9 | P2 | Main-thread cost: `previousSets` ~12 ms x ~10 calls per set check; history edit/delete runs the full PR recompute (~0.4 s) | `Stats.swift`, `HistoryComponents.swift:97-104` | Cache previous sets per exercise for the active workout; use the scoped recompute | previousSets cached per exercise for the active workout (ui-test, 2e1c539); History edit/delete use the scoped PR recompute (ui-test) |

## Held up
- All 1,349 workouts compared field by field against a Python reading of the raw CSV: 0 mismatches (5,802 sets, 3,801 rest rows).
- Export -> import into a fresh store keeps decimals, RPE, set types, notes with newlines/quotes/commas.
- PR maths: scoped recompute equals full recompute; 1RM nil at 0, 13+, 37 reps; warm-ups excluded; ties not PRs.
- Watch/lock-screen replays ignored; finish/cancel clear the single pending notification; widgets open the store read-only.

## Not checked
- Anything on a real device: race timing, notification banner, Live Activity on the lock screen, watch transport, clock changes.

# Round 2 (2026-12-10)

| # | Sev | Finding | Fix | Status |
|---|---|---|---|---|
| R2-1 | P1 | Template update on finish matched sets by position after unfinished sets were deleted and renumbered: skip set 1, complete 2-4 at 95, Discard -> template 95x7, 95x7, 95x6, 90x6 (opener lost, values shifted). Same after deleting a middle set and via watch Finish | Sets and exercise entries remember their template origin (`SetEntry.templateSetIndex`, `WorkoutExercise.templateExerciseIndex`, optional = lightweight migration; existing simulator store opened fine). One merge, `TemplateMerge.mergeIntoTemplate`, used by the automatic path, "Update Values", "Finish it and start new" and watch Finish (all go through `WorkoutSession.finish`). Old rewrite-to-today's-sets path deleted | fixed (polish). Tests `TemplateMergeTests` (13; was miscounted as 14, see R3-i): `skippedFirstSetKeepsOpener` (the repro, ends 80x10, 95x7, 95x7, 95x6), `deletedMiddleSetLeavesItsTemplateSet`, `addedSetIsAppended`, `addedExerciseIsAppendedAndUncheckedOnesAreNot`, `nothingCompletedChangesNothing`, `sameValuesReportNoChange`, `setTypeAndRestAreCopied`, `timedSetsCopySeconds`, `replacedExerciseDoesNotOverwriteTheOriginal`, `legacyWorkoutWithoutOriginsIsLeftAlone`, `performAgainMapsLegacyWorkoutsToTheTemplate`. Mutation (positional match) fails 4 of them |
| R2-2 | P2 | "Template updated" / "Update Template?" shown whenever the workout differed from the template, even when nothing would change | Summary flag and prompt come from a dry run of the same merge (`apply: false`) | fixed (polish) |
| R2-3 | P2 | `testA_MainLoop` depended on values earlier runs left in the template; `staticTexts["9"]` matched any "9"; `testTemplateNeverShrinks` only counted rows | DEBUG `-gymlogResetTemplate <name>` restores a template to 80x10, 90x9, 90x8, 90x8; testA asserts exact placeholders and reads set 2 through `detailSet-0-1`; testTemplateNeverShrinks finishes normally with set 1 skipped and asserts values `80x10, 95x9, 90x8, 90x8`, then the start-new row count | fixed (polish) |
| R2-4 | P3 | Lock-screen Done after the rest already expired recorded the idle time as rest | `QuickSet.restTaken` returns the planned total once the timer has run out (same as the relaunch path) | fixed (polish). Test `expiredRestRecordsPlannedTotal` |
| R2-5 | P3 | A failed first-launch import was invisible (`FirstLaunchImport.error` never shown) | `ImportFailedView` with the error and a Retry button (import is idempotent) | fixed (polish), not exercised in the simulator (no way to force the error without a test hook) |

Known limit: a workout started before origins existed (in progress during the upgrade) is not merged into its template at all, rather than guessed at.

# Round 3 (2026-12-10)

Root cause of R3-a..f: origins were POSITIONS (`templateSetIndex`/`templateExerciseIndex`), and placeholders /
tick-without-typing were by position and by exercise kind. Now every `TemplateExercise`/`TemplateSet` has a stable
`uid: UUID?` (optional = lightweight migration; set in `init`, backfilled by `TemplateMerge.ensureIDs` before any
origin is handed out), workouts store `templateExerciseID`/`templateSetID`, and the Int fields are removed.
Tests in `TemplateOriginTests` were each run against the old code first and failed (6 of 6 repros). Also fixed: the UI test helper `templateCard` only scrolled down, so `testTemplateNeverShrinks` could not find a card above the current scroll position on a fresh simulator; it now scrolls back up too.

| # | Sev | Finding | Fix | Test | Status |
|---|---|---|---|---|---|
| R3-a | P1 | Perform Again on an imported/legacy workout guessed origins by position | `populate(repeating:)` copies the past workout's origin ids only; legacy = values copied, no origins, template untouched | `performAgainOnLegacyWorkoutLeavesTemplateAlone`, `performAgainCopiesLegacyValuesWithoutOrigins` | fixed |
| R3-b | P1 | Delete set 1, tick the rest without typing -> 80x10, 80x10, 90x7, 90x7 | One placeholder rule `TemplateMerge.placeholder`: the set's OWN template set (by id), else last time's set at that position; used by the phone, "complete unfinished", watch and lock screen (`QuickSet.placeholder`) | `deletedFirstSetThenTickRestKeepsTemplate`; UI `testDeleteFirstSetThenTickRestKeepsTemplate` | fixed |
| R3-c | P1 | Perform Again kept appending added sets/exercises; dry run always "would change" | Appended template rows' ids are written back onto the workout set/entry (real run only), so merging again or Perform Again maps them | `performAgainDoesNotGrowTheTemplate` (3 repeats + double merge), `originMatchedAndAddedSetsMergeTogether` | fixed |
| R3-d | P2 | Editing the template mid-workout (editor rebuilt + renumbered everything) wrote into the wrong set | Origins are ids; the editor updates in place via `TemplateEditing.apply` (surviving rows keep ids); origins deleted from the template are skipped, never re-added | `templateSetDeletedMidWorkoutDoesNotShiftValues`, `editorDeleteMidWorkoutKeepsOrigins`, `deletedOriginsAreSkipped` (kills the "deleted origin falls back to a row" mutation) | fixed |
| R3-e | P2 | Reordering template exercises mid-workout appended both as duplicates | Same (ids, not positions) | `templateReorderedMidWorkoutDoesNotDuplicate`, `editorReorderMidWorkoutKeepsOrigins` | fixed |
| R3-f | P2 | Same exercise twice: second entry got the first entry's placeholder | Placeholder is per set by origin id, so per exercise entry | `duplicateExerciseEntriesKeepTheirOwnValues` | fixed |
| R3-g | P3 | "Finish It and Start New" with auto-update off never asked to update the template | StartView shows the same "Update Template" prompt (from the finish's dry run) and starts the next workout after the answer | none (UI path not automated) | fixed, build only |
| R3-h | P3 | Template editor save dropped `seconds` | Drafts carry `seconds`; in-place update never touches what the editor does not show | `editorKeepsSeconds` | fixed |
| R3-i | P3 | Docs said 14 TemplateMergeTests, suite had 13 | R2-1 row corrected | - | fixed |

Known limits: an exercise added to a workout started from a template whose template exercises were ALL removed from
the workout has no origins left, so that workout is treated like a legacy one (template untouched). Perform Again
keeps origins whose template row was deleted since, so the merge skips them instead of re-adding the deleted row.


# Round 4 (2026-12-10, re-check of 66ca8ed)

Verdict on the id-based merge: all six round-3 repros pass, 300-mix fuzz (dry run == real run, second merge changes nothing) clean, stores from 314d97d and 79cc1dc open and backfill ids.

| # | Sev | Finding | Fix | Status |
|---|---|---|---|---|
| R4-1 | P2 | Replacing an exercise mid-workout kept the old exercise's origins: ticks recorded the old template values (Chest 135x5 under Curl) and the merge appended them as a new template exercise | `TemplateMerge.replaceExercise` clears the entry's and its sets' origins; `WorkoutSession.replaceExercise` uses it | fixed (lead). Test `replacedExerciseDropsOrigins`, failed first with 2 issues |
| R4-2 | P3 | `ensureIDs` does not repair duplicate ids (no code path creates them) | none | open, accepted |
| R4-3 | P3 | Blank template sets fall back to last time's values by position | none | open, accepted |
| R4-4 | P3 | A workout in progress during the upgrade loses its origins (not merged; ticks use last time) | none | known limit |

Not checked in any round: the store upgrade on a real device, watch transport, the "Finish It and Start New" update prompt in the simulator.


# Pause (Round 5, 2026-12-10, re-check of 599216d)

Unit tests for pause/resume: `WorkoutPauseTests` (9, not 10 as first reported) + `PauseRound5Tests` (13).

| # | Sev | Finding | Fix | Test | Status |
|---|---|---|---|---|---|
| P5-1 | P2 | Watch Health workouts overlapped and counted the pause (resume restarted the session at the original start) | One Health session per active stretch: `HealthSessionPlan.step` ends the running session at the pause (snapshot `paused[]`, or the resumed workout's `lastPausedAt` if the paused snapshot was missed) and starts the next at the stretch start (`Workout.resumedAt`, sent as `stretchStart`), never before the previous end; `Watch/WorkoutManager.sync(snapshot:)` | `healthSessionsForTheVerifierRepro`, `healthSessionsWhenTheWatchMissedSnapshots`, `healthSessionStartIsCappedAndNothingToDoWhenUnchanged` | fixed (logic); real watch not checked |
| P5-2 | P3 | Launch repair paused a stray active workout at launch (invented 120 h) | Paused at its last activity (latest checked set, last resume, else start): `WorkoutPause.lastActivity` | `strayActivePausedAtItsLastActivity` | fixed |
| P5-3 | P3 | Finishing an older paused workout moved `lastPerformedAt` back and auto-merged older values | `WorkoutFinish.close`: `lastPerformedAt` never moves back; no automatic merge when the template's `lastPerformedAt` is after this workout's end (the "Update Template?" prompt can still apply it) | `olderPausedWorkoutDoesNotRollTemplateBack`, `sessionFinishOfAnOlderPausedWorkoutSkipsTheAutomaticMerge`, `sessionFinishAfterResumeMergesBecauseItEndedLast` | fixed |
| P5-4 | P3 | Start moved into a pause gave duration 0; a planned end was dropped on pause | Pauses stored as absolute spans (`pauseSpans`); `Workout.pausedTime(until:)` counts only the part inside [start, end]; a planned end earlier than now becomes the pause moment (`WorkoutPause.pauseMoment`) | `startMovedIntoAPauseClampsThePausedTime`, `plannedEndIsKeptAsThePauseMoment` | fixed |
| P5-5 | P3 | Workout resumed days later and finished today missing from Start's "Today" | Start queries `WorkoutPause.finished(endedSince:)` | `todayIncludesWorkoutsEndedTodayThatStartedEarlier` | fixed |
| P5-6 | P3 | Day duration (first start to last end) counts pauses and gaps | `WorkoutPause.activeTime(of:)` (sum of durations); widget "last workout" uses it | `visitActiveTimeLeavesOutPausesAndGaps`; `weekStreakLastDayAndCalendar` now expects 22 min, not the 27 min span | fixed (widget) |
| P5-6b | P3 | History day header (`Stats.GymDay.duration`) still shows the span | History day header uses `WorkoutPause.activeTime(of:)` (`HistoryWeeks.daySummary`); Profile "Average visit" counts only workouts that started and ended the same day (`ProfileStats.averageVisit`), so a workout resumed days later can't make a 72 h visit | `daySummaryCountsWorkoutsSetsAndVisitLength`, `averageVisitIgnoresAWorkoutFinishedDaysLater` | fixed |
| P5-6c | P3 | History start/end editor leaves recorded pauses, so 1:00-2:30 over a 2 h pause shows 0 | History editor saves times through `HistoryEdit.applyTimes` (calls `resetPausedTime` only when start or end changed) | `editedTimesReplaceRecordedPauses`, `editedTimesReplaceRecordedPausesOnlyWhenChanged` (90 min) | fixed |
| P5-7 | P3 | No test touched the WorkoutSession finish path | Bookkeeping moved to GymCore `WorkoutFinish.close` (called by `WorkoutSession.finish`) with 3 unit tests; 3 UI tests: `testFinishPausedFromStartWithoutResuming`, `testFinishCurrentAndResume`, `testPauseItAndStartNewFromATemplate` | see left | fixed |

Mutation check: reverting each fix (pause at launch, templateIsNewer false, no clamp, watch end = now, old Today predicate) fails the matching tests above.
