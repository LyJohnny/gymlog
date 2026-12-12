import SwiftUI
import UIKit

/// Horizontal swipe on the root screens moves to the neighbouring tab. A UIKit pan (not a SwiftUI DragGesture) so it
/// can stay out of everything else's way:
/// - only begins for a clearly sideways move (|vx| > 1.5 |vy|), so vertical scrolling wins;
/// - only when the touched screen's navigation stack is at its root (pushed screens keep the system swipe-back);
/// - never for touches inside something that scrolls sideways (chip rows), sliders, pickers, switches;
/// - a leftward drag that starts on a list row is left to the row's swipe actions (Edit / Delete); rows have no
///   leading actions, so a rightward drag on a row still changes tab. (Waiting for the row recognizer to fail
///   blocked rightward swipes on Exercises rows: it does not fail on a rightward drag; so the two run together.)
/// The pan itself lives on `PagerController`'s view (the pages), so the tab bar and the workout row never start it,
/// and neither does the workout sheet (presented above it).
final class TabSwipeGuard: NSObject, UIGestureRecognizerDelegate {
    private weak var touched: UIView?
    /// Every new touch on the pages (the pager follows the scroll view under it to shrink the bar).
    var onTouch: ((UIView?) -> Void)?

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touched = touch.view
        onTouch?(touch.view)
        var view = touch.view
        while let v = view {
            if let scroll = v as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 { return false }
            if v is UISlider || v is UIPickerView || v is UIDatePicker || v is UISwitch { return false }
            view = v.superview
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer, let view = pan.view else { return false }
        let v = pan.velocity(in: view)
        guard abs(v.x) > abs(v.y) * 1.5 else { return false }
        if v.x < 0 && Self.isInListRow(touched) { return false }
        return !Self.isPushed(touched)
    }

    /// A rightward drag on a row runs alongside the row's swipe recognizer (rows have only trailing actions, so it
    /// shows nothing); leftward drags on rows never begin here (see `gestureRecognizerShouldBegin`).
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        String(describing: type(of: other)).contains("Swipe")
    }

    static func isInListRow(_ view: UIView?) -> Bool {
        var v = view
        while let cur = v {
            if cur is UICollectionViewCell || cur is UITableViewCell { return true }
            v = cur.superview
        }
        return false
    }

    /// The touched view sits in a navigation stack with more than its root screen.
    static func isPushed(_ view: UIView?) -> Bool {
        var responder: UIResponder? = view
        while let r = responder {
            if let vc = r as? UIViewController, let nav = vc.navigationController ?? (vc as? UINavigationController) {
                return nav.viewControllers.count > 1
            }
            responder = r.next
        }
        return false
    }
}

extension AppTab {
    /// The tab `step` places to the right (+1) or left (-1) in the bar, nil past either end.
    func neighbour(_ step: Int) -> AppTab? {
        let all = AppTab.allCases
        guard let i = all.firstIndex(of: self) else { return nil }
        let j = i + step
        return all.indices.contains(j) ? all[j] : nil
    }
}
