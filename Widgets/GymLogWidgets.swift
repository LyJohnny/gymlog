import ActivityKit
import GymCore
import SwiftUI
import WidgetKit

@main
struct GymLogWidgets: WidgetBundle {
    var body: some Widget {
        ThisWeekWidget()
        LastDayWidget()
        CalendarWidget()
        LockScreenWidget()
        WorkoutLiveActivity()
    }
}

// MARK: Timeline

struct StatsEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// Reads the shared store read-only; refreshes at midnight (the app also reloads when a workout finishes).
struct StatsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatsEntry { StatsEntry(date: .now, snapshot: .empty()) }

    func getSnapshot(in context: Context, completion: @escaping (StatsEntry) -> Void) {
        completion(Self.entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatsEntry>) -> Void) {
        let entry = Self.entry()
        let midnight = Stats.calendar.nextDate(after: entry.date, matching: DateComponents(hour: 0, minute: 0, second: 5),
                                               matchingPolicy: .nextTime) ?? entry.date.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(midnight)))
    }

    static func entry(now: Date = .now) -> StatsEntry {
        let goal = AppSettings().weeklyGoal
        guard let container = try? GymStore.makeReadOnlyContainer() else {
            return StatsEntry(date: now, snapshot: .empty(now: now, weeklyGoal: goal))
        }
        return StatsEntry(date: now, snapshot: WidgetData.load(container: container, weeklyGoal: goal, now: now))
    }
}

private extension View {
    func widgetBackground() -> some View { containerBackground(WidgetColors.bg, for: .widget) }
}

// MARK: Widgets

struct ThisWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymLogThisWeek", provider: StatsProvider()) { entry in
            ThisWeekView(snapshot: entry.snapshot).widgetBackground()
        }
        .configurationDisplayName("This Week")
        .description("Gym days this week against your goal, and your streak.")
        .supportedFamilies([.systemSmall])
    }
}

struct LastDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymLogLastDay", provider: StatsProvider()) { entry in
            LastDayView(snapshot: entry.snapshot, now: entry.date).widgetBackground()
        }
        .configurationDisplayName("Last Gym Day")
        .description("Your last gym day and the two templates you haven't done in the longest.")
        .supportedFamilies([.systemMedium])
    }
}

struct CalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymLogCalendar", provider: StatsProvider()) { entry in
            CalendarWidgetView(entry: entry).widgetBackground()
        }
        .configurationDisplayName("Calendar")
        .description("This month with your workout days marked.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct CalendarWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatsEntry
    var body: some View {
        MonthCalendarView(snapshot: entry.snapshot, showsSummary: family == .systemMedium, now: entry.date)
    }
}

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymLogLockScreen", provider: StatsProvider()) { entry in
            LockWidgetView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("GymLog")
        .description("Gym days this week, or your last workout.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

private struct LockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatsEntry
    var body: some View {
        if family == .accessoryCircular {
            LockDaysView(snapshot: entry.snapshot)
        } else {
            LockLastWorkoutView(snapshot: entry.snapshot)
        }
    }
}

// MARK: Live Activity

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(WidgetColors.bg.opacity(0.92))
                .activitySystemActionForegroundColor(WidgetColors.text)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("GymLog", systemImage: "figure.strengthtraining.traditional")
                        .font(.headline).foregroundStyle(WidgetColors.good).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.visibleRest(isStale: context.isStale) != nil {
                        ActivityButton(state: context.state, isStale: context.isStale)
                    } else {
                        ActivityElapsed(state: context.state)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandExpandedBottom(state: context.state, isStale: context.isStale).padding(.horizontal, 4)
                }
            } compactLeading: {
                IslandIcon()
            } compactTrailing: {
                IslandCompactTrailing(state: context.state, isStale: context.isStale)
            } minimal: {
                IslandCompactTrailing(state: context.state, isStale: context.isStale, width: 36).font(.caption2)
            }
            .keylineTint(WidgetColors.accent)
        }
    }
}
