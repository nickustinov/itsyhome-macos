//
//  DrawerView.swift
//  macOSBridge
//
//  Shows what's in it by sliding open downwards, and hides it by sliding shut
//

import AppKit

final class DrawerView: NSView {

    private let content: NSView
    private let gap: CGFloat
    /// Only its height moves. Animating the window's layout instead would
    /// also slide what's above: the page's stack lays its cards out from
    /// the bottom, so all their frames change.
    private var height: NSLayoutConstraint!
    private(set) var isOpen = false

    /// - Parameter gap: above the content while open.
    init(_ content: NSView, gap: CGFloat) {
        self.content = content
        self.gap = gap
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = true
        content.translatesAutoresizingMaskIntoConstraints = false
        content.alphaValue = 0
        addSubview(content)

        // While the height is set, the content hangs below it and is cut off
        let fits = content.bottomAnchor.constraint(equalTo: bottomAnchor)
        fits.priority = .defaultHigh
        height = heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: gap),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            fits,
            height
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Without moving when Reduce Motion is on.
    func setOpen(_ isOpen: Bool) {
        guard isOpen != self.isOpen else { return }
        self.isOpen = isOpen
        superview?.layoutSubtreeIfNeeded()
        let from = frame.height
        let to = isOpen ? gap + content.fittingSize.height : 0
        height.constant = from
        height.isActive = true
        let moves = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = moves ? 0.22 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            height.animator().constant = to
            content.animator().alphaValue = isOpen ? 1 : 0
        } completionHandler: { [weak self] in
            // Open, it follows the content, which can change
            guard let self, self.isOpen else { return }
            height.isActive = false
        }
    }
}
