//
//  CameraPanelPlacement.swift
//  macOSBridge
//
//  Where the pinned camera grid and the cameras opened from it go
//

import CoreGraphics

/// Frames for the camera grid pinned out of the menu bar, in screen
/// coordinates. Screens are passed in as their visible frames, so this is
/// plain geometry and testable without windows.
enum CameraPanelPlacement {

    /// Gap to the screen edges when the grid has to find a new place.
    private static let margin: CGFloat = 16

    /// Where the pinned grid opens: where it was left, within the panel's
    /// size bounds and on the screen that shows most of it. When that screen
    /// is gone (a display unplugged) it moves to the top right of `fallback`.
    static func poppedOutGridFrame(saved: CGRect, screens: [CGRect], fallback: CGRect) -> CGRect {
        let size = CGSize(
            width: min(max(saved.width, CameraPanelBounds.minWidth), CameraPanelBounds.maxWidth),
            height: min(max(saved.height, CameraPanelBounds.minHeight), CameraPanelBounds.maxHeight)
        )
        let frame = CGRect(origin: saved.origin, size: size)
        if let screen = screenShowingMost(of: frame, in: screens) {
            return clamp(frame, into: screen)
        }
        let topRight = CGRect(x: fallback.maxX - size.width - margin, y: fallback.maxY - size.height - margin,
                              width: size.width, height: size.height)
        return clamp(topRight, into: fallback)
    }

    /// A camera opened from the pinned grid takes the grid's place: same top
    /// left corner, kept on the grid's screen.
    static func streamFrame(size: CGSize, anchoredTo grid: CGRect, screens: [CGRect]) -> CGRect {
        let frame = CGRect(x: grid.minX, y: grid.maxY - size.height, width: size.width, height: size.height)
        guard let screen = screenShowingMost(of: grid, in: screens) else { return frame }
        return clamp(frame, into: screen)
    }

    /// When that camera is dragged, the grid it came from follows: its top
    /// left corner goes where the camera's is.
    static func gridFrame(following stream: CGRect, gridSize: CGSize) -> CGRect {
        CGRect(x: stream.minX, y: stream.maxY - gridSize.height, width: gridSize.width, height: gridSize.height)
    }

    /// A camera reached with the arrow keys takes the open camera's place:
    /// same top left corner and width, narrower only when it would be taller
    /// than the screen.
    static func steppedStreamFrame(from anchor: CGRect, aspectRatio: CGFloat, widths: ClosedRange<CGFloat>, screens: [CGRect]) -> CGRect {
        let screen = screenShowingMost(of: anchor, in: screens)
        let fitting = min(anchor.width, (screen?.height ?? .infinity) * aspectRatio)
        let width = min(max(fitting, widths.lowerBound), widths.upperBound)
        return streamFrame(size: CGSize(width: width, height: width / aspectRatio), anchoredTo: anchor, screens: screens)
    }

    /// Shrinks the frame to the screen if needed, then moves it fully onto it.
    static func clamp(_ frame: CGRect, into screen: CGRect) -> CGRect {
        let width = min(frame.width, screen.width)
        let height = min(frame.height, screen.height)
        let x = min(max(frame.minX, screen.minX), screen.maxX - width)
        let y = min(max(frame.minY, screen.minY), screen.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func screenShowingMost(of frame: CGRect, in screens: [CGRect]) -> CGRect? {
        func area(_ screen: CGRect) -> CGFloat {
            let overlap = screen.intersection(frame)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        return screens.filter { area($0) > 0 }.max { area($0) < area($1) }
    }
}
