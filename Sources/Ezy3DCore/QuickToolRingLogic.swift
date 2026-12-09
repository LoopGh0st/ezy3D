import CoreGraphics
import Foundation

// MARK: - Clean Double-Tap Command (⌘ ⌘) Detector

/// Pure state machine that detects a crisp double-tap of bare `⌘ Command` without false triggers
/// during keyboard shortcuts (`⌘Z`, `⌘C`, `⌘S`), Shift/Option/Control combos, or long holds.
public struct CommandDoubleTapDetector: Equatable, Sendable {
    public var maxTapIntervalSeconds: TimeInterval
    public var maxHoldDurationSeconds: TimeInterval

    private var isCommandDown: Bool = false
    private var commandDownTime: TimeInterval = 0
    private var pressWasClean: Bool = false
    private var lastCleanTapReleaseTime: TimeInterval = -10.0

    public init(
        maxTapIntervalSeconds: TimeInterval = 0.38,
        maxHoldDurationSeconds: TimeInterval = 0.32
    ) {
        self.maxTapIntervalSeconds = maxTapIntervalSeconds
        self.maxHoldDurationSeconds = maxHoldDurationSeconds
    }

    /// Call on `.flagsChanged`. Returns `true` when the second clean Command tap completes.
    public mutating func handleFlagsChanged(
        commandPressed: Bool,
        otherModifiersPressed: Bool,
        timestamp: TimeInterval
    ) -> Bool {
        if commandPressed {
            if !isCommandDown {
                isCommandDown = true
                commandDownTime = timestamp
                pressWasClean = !otherModifiersPressed
            } else if otherModifiersPressed {
                pressWasClean = false
                lastCleanTapReleaseTime = -10.0
            }
            return false
        } else if isCommandDown {
            isCommandDown = false
            let holdDuration = timestamp - commandDownTime
            let wasQuickCleanTap = pressWasClean && !otherModifiersPressed && holdDuration <= maxHoldDurationSeconds
            pressWasClean = false

            guard wasQuickCleanTap else {
                lastCleanTapReleaseTime = -10.0
                return false
            }

            if (timestamp - lastCleanTapReleaseTime) <= maxTapIntervalSeconds {
                lastCleanTapReleaseTime = -10.0
                return true
            } else {
                lastCleanTapReleaseTime = timestamp
                return false
            }
        }
        return false
    }

    /// Call on any `.keyDown` or mouse click to invalidate an in-progress Command hold (e.g. `⌘Z`, `⌘C`, `⌘+Click`).
    public mutating func handleNonModifierInput() {
        pressWasClean = false
        lastCleanTapReleaseTime = -10.0
    }

    public mutating func reset() {
        isCommandDown = false
        pressWasClean = false
        lastCleanTapReleaseTime = -10.0
    }
}

// MARK: - Quick Tool Ring Placement & Radial Math

public enum QuickToolRingLayout {
    /// Computes the screen-space center of the radial tool ring inside `viewportSize`:
    /// - If `isPointerInsideViewport` and `pointer` lies inside `viewportSize`, anchors at `pointer`,
    ///   clamped safely inside `[safeMargin, size - safeMargin]` so no tool button ever clips off-edge.
    /// - Otherwise (pointer outside viewport, over Inspector/toolbar, or unknown), anchors dead-center!
    public static func resolvedCenter(
        pointer: CGPoint?,
        isPointerInsideViewport: Bool,
        viewportSize: CGSize,
        outerRadius: CGFloat = 196.0
    ) -> CGPoint {
        let mid = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
        guard viewportSize.width > 1, viewportSize.height > 1 else { return mid }

        guard isPointerInsideViewport,
              let pt = pointer,
              pt.x >= 0, pt.x <= viewportSize.width,
              pt.y >= 0, pt.y <= viewportSize.height else {
            return mid
        }

        let marginX = min(outerRadius, viewportSize.width * 0.48)
        let marginY = min(outerRadius, viewportSize.height * 0.48)
        let clampedX = min(max(pt.x, marginX), viewportSize.width - marginX)
        let clampedY = min(max(pt.y, marginY), viewportSize.height - marginY)
        return CGPoint(x: clampedX, y: clampedY)
    }

    /// Computes the `(dx, dy)` offset from the ring center for item `index` of `count` starting at 12 o'clock clockwise.
    public static func itemOffset(index: Int, count: Int, radius: CGFloat) -> CGPoint {
        guard count > 0 else { return .zero }
        let angle = -CGFloat.pi * 0.5 + (CGFloat(index) / CGFloat(count)) * (CGFloat.pi * 2.0)
        return CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
    }
}
