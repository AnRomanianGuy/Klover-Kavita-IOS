import SwiftUI
import UIKit

// What the phone knows about its hinge, for the foldable iPhone. The system reports only how open the hinge is (its angle, and whether it
// is closed, part open or fully open); where the fold lies is known from the screen: it runs through the middle of the inner display's
// long side, so a window wider than it is tall has the fold standing upright in the middle (the pages of a book), and a taller one has it
// lying across (a laptop: the screen above, a flat half below). Like the Android app, the device counts as bent once the angle is under
// 170 degrees, and as straight again only past 173, so the layout does not flicker at the edge.
@MainActor
@Observable
final class FoldState {
    enum Posture { case tabletop, book }

    // a hinge has reported: false on a phone that does not fold
    private(set) var available = false
    private(set) var angle: CGFloat = .pi
    private(set) var bent = false

    private static let limit: CGFloat = 170 * .pi / 180
    private static let release: CGFloat = 173 * .pi / 180

    // the posture a window of this size is in, or nil when the phone is straight, closed or does not fold
    func posture(for size: CGSize) -> Posture? {
        guard bent, size.width > 0, size.height > 0 else { return nil }
        return size.width > size.height ? .book : .tabletop
    }

    // from the system: `open` is whether the hinge is part open (the phone is bent), and the angle is in radians
    func receive(partlyOpen: Bool, angle: CGFloat) {
        available = true
        self.angle = angle
        let now = partlyOpen && (bent ? angle < Self.release : angle < Self.limit)
        if now != bent { bent = now }
    }

    func unavailable() {
        available = false
        bent = false
    }
}

// Listens to the hinge for the view it is put in. Nothing happens on a device that does not fold.
struct HingeReader: UIViewRepresentable {
    let fold: FoldState

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        if #available(iOS 27.1, *) {
            let interaction = UIHingeInteraction { [weak fold] _, update in
                guard let fold else { return }
                guard let hinge = update.hinge else { fold.unavailable(); return }
                switch hinge.status {
                case .unknown: fold.unavailable()
                case .closed, .fullyOpen: fold.receive(partlyOpen: false, angle: hinge.angle)
                case .partiallyOpen: fold.receive(partlyOpen: true, angle: hinge.angle)
                @unknown default: fold.unavailable()
                }
            }
            view.addInteraction(interaction)
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
