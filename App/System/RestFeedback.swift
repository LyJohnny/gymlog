import AudioToolbox
import GymCore
import UIKit
import UserNotifications

/// Foreground side of "rest complete": no banner (WorkoutSession shows its toast and haptic), just a short sound when
/// the timer sound setting is on. Also the notification-centre delegate: hides the banner in the foreground and runs its
/// buttons.
@MainActor
final class RestFeedback: NSObject, UNUserNotificationCenterDelegate {
    private var timer: Timer?

    /// During launch, before iOS hands over a tapped button (it starts the app in the background for one).
    func install() {
        UNUserNotificationCenter.current().delegate = self
        RestNotifications.registerActions()
    }

    /// Arms the sound for the timer's end (running timers only; replaces any previous one).
    func arm(_ state: RestTimerState?) {
        timer?.invalidate()
        timer = nil
        guard let end = RestNotice.fireDate(for: state) else { return }
        let t = Timer(fire: end, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { Self.play(endedAt: end) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static func play(endedAt end: Date) {
        // A timer that fires late (app was suspended) is stale: the notification already played.
        guard UIApplication.shared.applicationState == .active, abs(end.timeIntervalSinceNow) < 2 else { return }
        if AppSettings().sound { AudioServicesPlaySystemSound(1007) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        notification.request.identifier == RestNotice.identifier ? [] : [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await LockScreenActions.respond(to: response.actionIdentifier, userInfo: response.notification.request.content.userInfo)
    }
}
