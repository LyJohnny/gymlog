import CoreText
import Foundation
import Testing
import UserNotifications
#if canImport(AppKit)
import AppKit
#endif
@testable import GymCore

// Watch app rest logic (Watch/WatchRestLogic.swift, compiled into this test target through a symlink).

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let wid = UUID(), s1 = UUID(), s2 = UUID()

private func phoneSnapshot() -> WatchSnapshot {
    WatchSnapshot(active: .init(id: wid, name: "Chest", startedAt: t0, exercises: [
        .init(name: "Chest Press (Machine)", weightStep: 5, sets: [
            .init(id: s1, order: 0, placeholderWeight: 90, placeholderReps: 8, restSeconds: 90),
            .init(id: s2, order: 1, placeholderWeight: 90, placeholderReps: 8, restSeconds: 90),
        ]),
    ]), generatedAt: t0)
}
private func tick(_ set: UUID, at date: Date = t0) -> WatchCommand {
    WatchCommand(.completeSet(workoutID: wid, setID: set, weight: nil, reps: nil), sentAt: date)
}

// MARK: Ring fit

@Test(arguments: [70.0, 80, 95, 110, 125, 140, 160], ["0:58", "10:00", "1:00:00"])
func restDigitsStayInsideTheRing(diameter: Double, text: String) {
    let line = 7.0
    let size = RestDial.fontSize(diameter: diameter, lineWidth: line, text: text)
    #expect(size > 0)
    let corner = hypot(RestDial.textWidth(text, size: size) / 2, RestDial.cornerHeight * size)
    #expect(corner <= diameter / 2 - line)
}

#if canImport(AppKit)
@Test(arguments: ["0:58", "8:88", "10:00", "1:00:00"]) func restDialWidthsCoverTheRealFont(text: String) {
    let font = NSFont.monospacedDigitSystemFont(ofSize: 40, weight: .bold)
    let real = (text as NSString).size(withAttributes: [.font: font]).width
    #expect(real <= RestDial.textWidth(text, size: 40))
}
#endif

@Test func alwaysOnTextHasNoSeconds() {
    #expect(RestDial.coarse(59) == "<1 min")
    #expect(RestDial.coarse(60) == "1 min")
    #expect(RestDial.coarse(61) == "2 min")
}

// MARK: One alert per rest end

@Test func watchLeavesTheAlertToAPhoneThatHasTheTimer() {
    let resting = phoneSnapshot().applying(tick(s1), now: t0).rest
    #expect(!RestAlert.watchSchedules(shown: resting, phone: resting, phoneInRange: true, now: t0))
    #expect(RestAlert.watchSchedules(shown: resting, phone: resting, phoneInRange: false, now: t0))
    #expect(RestAlert.watchSchedules(shown: resting, phone: nil, phoneInRange: true, now: t0)) // tick not confirmed yet
    #expect(RestAlert.watchSchedules(shown: resting?.adjusted(by: 15, now: t0), phone: resting, phoneInRange: true, now: t0))
}

// Seen in the paired simulators: going to the watch face made the phone "unreachable" and scheduled a second alert.
@Test func leavingTheAppDoesNotMeanThePhoneIsAway() {
    #expect(RestAlert.phoneInRange(before: true, isReachable: false, canReach: false))
    #expect(!RestAlert.phoneInRange(before: true, isReachable: false, canReach: true))
    #expect(!RestAlert.phoneInRange(before: false, isReachable: false, canReach: false))
    #expect(RestAlert.phoneInRange(before: false, isReachable: true, canReach: false))
}

@Test func noAlertWithoutARunningRest() {
    let resting = phoneSnapshot().applying(tick(s1), now: t0).rest!
    #expect(!RestAlert.watchSchedules(shown: nil, phone: nil, phoneInRange: false, now: t0))
    #expect(!RestAlert.watchSchedules(shown: resting.paused(at: t0), phone: nil, phoneInRange: false, now: t0))
    #expect(!RestAlert.watchSchedules(shown: resting, phone: nil, phoneInRange: false, now: t0.addingTimeInterval(90)))
}

// MARK: Phone away

@Test func offlineRestIsNotRestartedByARefresh() {
    let pending = [tick(s1)]
    let later = phoneSnapshot().shown(pending: pending, extra: nil, now: t0.addingTimeInterval(60))
    #expect(later.rest?.endsAt == t0.addingTimeInterval(90))
    let over = phoneSnapshot().shown(pending: pending, extra: nil, now: t0.addingTimeInterval(90))
    #expect(over.rest == nil)
    #expect(over.nextSet?.set.id == s2)
}

@Test func offlinePlus15AddsToTheRunningRest() {
    let plus = WatchCommand(.adjustRest(workoutID: wid, setID: s1, seconds: 15), sentAt: t0.addingTimeInterval(60))
    let shown = phoneSnapshot().shown(pending: [tick(s1), plus], extra: nil, now: t0.addingTimeInterval(61))
    #expect(shown.rest?.endsAt == t0.addingTimeInterval(105))
}

@Test func watchOnlyExtraRestShowsUntilItEndsOrThePhoneHasOne() {
    let extra = RestTimerState.start(seconds: 15, now: t0, setID: s1, exerciseName: "", nextSetText: "")
    #expect(phoneSnapshot().shown(pending: [], extra: extra, now: t0).rest == extra)
    #expect(phoneSnapshot().shown(pending: [], extra: extra, now: t0.addingTimeInterval(15)).rest == nil)
    #expect(phoneSnapshot().shown(pending: [tick(s2)], extra: extra, now: t0).rest?.setID == s2)
    #expect(WatchSnapshot().shown(pending: [], extra: extra, now: t0).rest == nil)
}

@Test func queuedTickKeepsTheNewerRestOfThePhone() {
    var phone = phoneSnapshot()
    phone.rest = .start(seconds: 90, now: t0.addingTimeInterval(300), setID: UUID(), exerciseName: "", nextSetText: "")
    let shown = phone.shown(pending: [tick(s1)], extra: nil, now: t0.addingTimeInterval(320))
    #expect(shown.rest == phone.rest)
    #expect(shown.active?.exercises[0].sets[0].isDone == true)
}

// MARK: Notification buttons

@Test func restNotificationCarriesItsButtonsAndIds() throws {
    let snap = phoneSnapshot().applying(tick(s1), now: t0)
    let content = RestAlert.content(for: snap.rest!, in: snap)
    #expect(content.interruptionLevel == .timeSensitive)
    #expect(content.body == "90 lb × 8, set 2 of 2\nChest Press (Machine)")
    let category = try #require(RestAlert.categories.first { $0.identifier == content.categoryIdentifier })
    #expect(category.actions.map(\.title) == ["Done", "+15 s", "Open"])
    // Done and +15 s run without opening the app.
    #expect(category.actions.map { $0.options.contains(.foreground) } == [false, false, true])
    #expect(PropertyListSerialization.propertyList(content.userInfo, isValidFor: .binary))
}

@Test func lastSetNotificationHasNoDone() throws {
    let snap = phoneSnapshot().applying(tick(s1), now: t0).applying(tick(s2), now: t0)
    let content = RestAlert.content(for: snap.rest!, in: snap)
    let category = try #require(RestAlert.categories.first { $0.identifier == content.categoryIdentifier })
    #expect(category.actions.map(\.title) == ["+15 s", "Open"])
    #expect(content.body == "Last set done")
}

@Test func doneTicksTheNextSetOnce() {
    let end = t0.addingTimeInterval(91)
    let resting = phoneSnapshot().applying(tick(s1), now: t0)
    let info = RestAlert.content(for: resting.rest!, in: resting).userInfo
    var over = resting; over.rest = nil
    #expect(RestAlert.response(to: RestAlert.doneAction, userInfo: info, snapshot: over, now: end) == .complete(workoutID: wid, setID: s2))
    let ticked = over.applying(tick(s2), now: end)
    #expect(RestAlert.response(to: RestAlert.doneAction, userInfo: info, snapshot: ticked, now: end) == .nothing)
    #expect(RestAlert.response(to: RestAlert.extendAction, userInfo: info, snapshot: ticked, now: end) == .nothing)
    var other = over; other.active?.id = UUID()
    #expect(RestAlert.response(to: RestAlert.doneAction, userInfo: info, snapshot: other, now: end) == .nothing)
    #expect(RestAlert.response(to: RestAlert.doneAction, userInfo: info, snapshot: WatchSnapshot(), now: end) == .nothing)
    #expect(RestAlert.response(to: RestAlert.doneAction, userInfo: [:], snapshot: over, now: end) == .nothing)
}

@Test func plus15ExtendsOnlyARestThatIsOver() {
    let end = t0.addingTimeInterval(91)
    let resting = phoneSnapshot().applying(tick(s1), now: t0)
    let info = RestAlert.content(for: resting.rest!, in: resting).userInfo
    #expect(RestAlert.response(to: RestAlert.extendAction, userInfo: info, snapshot: resting, now: end) == .extend)
    #expect(RestAlert.response(to: RestAlert.extendAction, userInfo: info, snapshot: resting, now: t0) == .nothing)
    #expect(RestAlert.response(to: RestAlert.openAction, userInfo: info, snapshot: resting, now: end) == .nothing)
}
