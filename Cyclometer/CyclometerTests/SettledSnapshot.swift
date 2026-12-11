import SnapshotTesting
import SwiftUI
import UIKit

extension Snapshotting where Value: SwiftUI.View, Format == UIImage {
    /// A key-window image of a view that has been on screen for `settle` seconds first (#666).
    ///
    /// Liquid Glass draws from what is behind it, and that takes the render server a frame or more.
    /// SnapshotTesting's `.image(drawHierarchyInKeyWindow: true, …)` builds the view and captures it
    /// in one run-loop turn, so it always gets the glass's first frame. Usually that frame is complete;
    /// in a full run, under load, it sometimes isn't, and the glass misses the content it bends (the
    /// slot border's dashes through a ride-control disc). `.wait(for:on:)` doesn't help: it pauses
    /// before the view exists.
    ///
    /// This attaches the view to the key window exactly as SnapshotTesting 1.19.2 does
    /// (`prepareView` and `add(traits:viewController:to:)` in `Common/View.swift`), lets the run loop
    /// turn for `settle`, then captures as it does. Only the wait differs, so the references stay the
    /// library's. The comparison is the library's `diffing`, unchanged.
    ///
    /// - Parameters:
    ///   - config: The device. Its size sizes the key window; its traits are merged under `traits`.
    ///     Its safe area isn't applied: in the key window, the window's own safe area is, as in the library.
    ///   - traits: Pass `.snapshot(…)` (`SnapshotTraits.swift`).
    ///   - settle: Seconds on screen before the capture. Keep it under `assertSnapshot`'s 5 s timeout.
    static func settledKeyWindowImage(
        config: ViewImageConfig,
        traits: UITraitCollection,
        settle: TimeInterval = 1
    ) -> Snapshotting {
        Snapshotting<UIImage, UIImage>.image(scale: traits.displayScale).asyncPullback { view in
            Async { callback in
                guard let window = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .flatMap(\.windows)
                    .first(where: \.isKeyWindow)
                else {
                    fatalError("settledKeyWindowImage needs a host application with a key window")
                }
                let controller = UIHostingController(rootView: view)
                let size = config.size ?? controller.sizeThatFits(in: .zero)
                controller.view.frame.size = size
                window.frame.size = size
                let detach = attach(
                    controller,
                    to: window,
                    traits: UITraitCollection(traitsFrom: [config.traits, traits])
                )
                DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
                    let view = controller.view!
                    let image = UIGraphicsImageRenderer(bounds: view.bounds, format: .init(for: traits)).image { _ in
                        view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
                    }
                    detach()
                    callback(image)
                }
            }
        }
    }
}

/// SnapshotTesting 1.19.2's `add(traits:viewController:to:)`, for a controller that isn't the window's
/// root: a clear root controller holds it, with the traits as its override. Returns the undo.
private func attach(
    _ viewController: UIViewController,
    to window: UIWindow,
    traits: UITraitCollection
) -> () -> Void {
    let root = UIViewController()
    root.view.backgroundColor = .clear
    root.view.frame = window.frame
    root.view.translatesAutoresizingMaskIntoConstraints = viewController.view.translatesAutoresizingMaskIntoConstraints
    root.preferredContentSize = root.view.frame.size
    viewController.view.frame = root.view.frame
    root.view.addSubview(viewController.view)
    viewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    root.addChild(viewController)
    root.setOverrideTraitCollection(traits, forChild: viewController)
    viewController.didMove(toParent: root)

    window.rootViewController = root

    root.beginAppearanceTransition(true, animated: false)
    root.endAppearanceTransition()

    root.view.setNeedsLayout()
    root.view.layoutIfNeeded()
    viewController.view.setNeedsLayout()
    viewController.view.layoutIfNeeded()

    return {
        root.beginAppearanceTransition(false, animated: false)
        viewController.willMove(toParent: nil)
        viewController.view.removeFromSuperview()
        viewController.removeFromParent()
        viewController.didMove(toParent: nil)
        root.endAppearanceTransition()
        window.rootViewController = nil
    }
}
