//
//  SettingsIconTile.swift
//  macOSBridge
//
//  White icon on a coloured rounded tile, as in the System Settings sidebar
//

import AppKit

final class SettingsIconTile: NSView {

    private let color: NSColor

    init(section: SettingsSection, size: CGFloat) {
        // System Settings draws the same tiles in light and dark mode, while
        // system colours get lighter in the dark
        var tileColor = section.tileColor
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            tileColor = section.tileColor.usingColorSpace(.sRGB) ?? section.tileColor
        }
        color = tileColor
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = section.tileIcon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.contentTintColor = .white
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: size * 0.7),
            iconView.heightAnchor.constraint(equalToConstant: size * 0.7)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.width * 0.26
        let top = color.blended(withFraction: 0.06, of: .white) ?? color
        NSGradient(starting: color, ending: top)?.draw(in: NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius), angle: 90)
    }
}

/// Small "PRO" chip for what the free tier doesn't include.
final class ProBadge: NSView {

    private let label = NSTextField(labelWithString: "PRO")

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        label.font = .systemFont(ofSize: 8, weight: .bold)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 14),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// On a selected sidebar row the blue chip would disappear.
    var isOnSelection = false {
        didSet {
            label.textColor = isOnSelection ? .controlAccentColor : .white
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        (isOnSelection ? NSColor.white : .systemBlue).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
    }
}
