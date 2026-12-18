import SwiftUI
@preconcurrency import AppKit

/// High-Contrast Modern macOS Studio palette & shared UI components for MacPhotosClean.
public enum DesignTokens {
    // MARK: - Adaptive Color Helper

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0 / 255.0, green: c.1 / 255.0, blue: c.2 / 255.0, alpha: c.3)
        })
    }

    // MARK: - Layered Studio Surfaces (High Contrast in Light & Dark)

    /// Main content canvas: Dark #0F1117 | Light #FFFFFF
    public static let canvasBackground = adaptive(
        light: (255, 255, 255, 1.0),
        dark: (15, 17, 23, 1.0)
    )

    /// Left sidebar & secondary rail: Dark #161923 | Light #F1F4F9
    public static let sidebarBackground = adaptive(
        light: (241, 244, 249, 1.0),
        dark: (22, 25, 35, 1.0)
    )

    /// Toolbars & flat control bands: Dark #161923 | Light #F4F6FA
    public static let panelBackground = adaptive(
        light: (244, 246, 250, 1.0),
        dark: (22, 25, 35, 1.0)
    )

    /// Elevated card surface: Dark #1D2130 | Light #F7F9FC
    public static let cardSurface = adaptive(
        light: (247, 249, 252, 1.0),
        dark: (29, 33, 48, 1.0)
    )

    /// Alias kept for elevated containers
    public static let elevatedBackground = cardSurface

    /// Crisp structural border: Dark white 10% | Light #D8DEE9
    public static let hairline = adaptive(
        light: (216, 222, 233, 1.0),
        dark: (255, 255, 255, 0.10)
    )

    // MARK: - High-Contrast Typography Colors

    /// Primary ink: Dark #F4F6FA | Light #111827
    public static let primaryText = adaptive(
        light: (17, 24, 39, 1.0),
        dark: (244, 246, 250, 1.0)
    )

    /// Crisp secondary ink (never muddy): Dark #A0A8BE | Light #4B5563
    public static let secondaryText = adaptive(
        light: (75, 85, 99, 1.0),
        dark: (160, 168, 190, 1.0)
    )

    /// Subtle muted caption ink
    public static let tertiaryText = adaptive(
        light: (107, 114, 128, 1.0),
        dark: (122, 131, 156, 1.0)
    )

    // MARK: - Vibrant Modern Studio Accents

    /// Primary Indigo #5B5BF6
    public static let accent = Color(red: 91.0 / 255.0, green: 91.0 / 255.0, blue: 246.0 / 255.0)
    /// Secondary Violet #7C5CFF
    public static let accentViolet = Color(red: 124.0 / 255.0, green: 92.0 / 255.0, blue: 255.0 / 255.0)

    /// Hero Indigo-Violet gradient for active sidebar tabs & primary Studio CTAs
    public static let accentGradient = LinearGradient(
        colors: [accent, accentViolet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Emerald #16A34A for Kept / Success
    public static let keep = Color(red: 22.0 / 255.0, green: 163.0 / 255.0, blue: 74.0 / 255.0)
    /// Rose-Red #E11D48 for Destructive / Delete
    public static let destructive = Color(red: 225.0 / 255.0, green: 29.0 / 255.0, blue: 72.0 / 255.0)
    /// Amber #D97706 for Warnings / Recommended
    public static let warning = Color(red: 217.0 / 255.0, green: 119.0 / 255.0, blue: 6.0 / 255.0)
    /// Pink-Rose #EC4899 for Favorites / Picks
    public static let favorite = Color(red: 236.0 / 255.0, green: 72.0 / 255.0, blue: 153.0 / 255.0)

    public static let mutedTagBackground = adaptive(
        light: (226, 232, 240, 0.85),
        dark: (255, 255, 255, 0.08)
    )

    // MARK: - Unified Radii & Spacing

    public static let cardRadius: CGFloat = 10
    public static let controlRadius: CGFloat = 7
    public static let tagRadius: CGFloat = 5
    public static let barHorizontalPadding: CGFloat = 16
    public static let barVerticalPadding: CGFloat = 10
    public static let gridSpacing: CGFloat = 10
    public static let thumbnailTargetSize = CGSize(width: 240, height: 240)

    // MARK: - Tag Helpers

    public static func cleanTag(_ raw: String) -> String {
        let filtered = raw.unicodeScalars.filter { scalar in
            !scalar.properties.isEmojiPresentation && scalar.value != 0x26A0 && scalar.value != 0xFE0F
        }
        return String(String.UnicodeScalarView(filtered))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isWarningTag(_ raw: String) -> Bool {
        raw.localizedCaseInsensitiveContains("nhắm mắt")
            || raw.localizedCaseInsensitiveContains("mờ")
            || raw.localizedCaseInsensitiveContains("thiếu sáng")
            || raw.localizedCaseInsensitiveContains("cháy sáng")
            || raw.localizedCaseInsensitiveContains("tối")
    }

    public static func isSevereTag(_ raw: String) -> Bool {
        raw.localizedCaseInsensitiveContains("nhắm mắt")
            || raw.localizedCaseInsensitiveContains("mờ mặt")
    }
}

// MARK: - Studio Components

/// Crisp Studio section label for sidebar and workspace headers.
public struct StudioSectionHeader: View {
    public let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(DesignTokens.tertiaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// High-contrast Studio pill badge.
public struct StudioBadge: View {
    public let text: String
    public let tint: Color
    public let filled: Bool

    public init(_ text: String, tint: Color = DesignTokens.accent, filled: Bool = false) {
        self.text = text
        self.tint = tint
        self.filled = filled
    }

    public var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                filled ? tint : tint.opacity(0.15),
                in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius)
            )
            .foregroundStyle(filled ? Color.white : tint)
    }
}

/// Crisp, flat text-only filter chip using the Studio palette.
public struct QuietFilterChip: View {
    public let title: String
    public let count: Int?
    public let isSelected: Bool
    public let action: () -> Void

    public init(title: String, count: Int? = nil, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.count = count
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                if let count {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : DesignTokens.secondaryText)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                        .fill(DesignTokens.accentGradient)
                } else {
                    RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                        .fill(DesignTokens.cardSurface)
                }
            }
            .foregroundStyle(isSelected ? Color.white : DesignTokens.primaryText)
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                    .stroke(isSelected ? Color.clear : DesignTokens.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// Neutral Studio skeleton placeholder for thumbnails while decoding.
public struct QuietSkeletonTile: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(DesignTokens.cardSurface)
    }
}

/// Crisp text-only tag badge for AI quality signals.
public struct QuietTagPill: View {
    public let rawTag: String

    public init(_ rawTag: String) {
        self.rawTag = rawTag
    }

    public var body: some View {
        let label = DesignTokens.cleanTag(rawTag)
        let isSevere = DesignTokens.isSevereTag(rawTag)
        let isWarning = DesignTokens.isWarningTag(rawTag)

        let fg: Color = isSevere
            ? DesignTokens.destructive
            : (isWarning ? DesignTokens.warning : DesignTokens.secondaryText)
        let bg: Color = isSevere
            ? DesignTokens.destructive.opacity(0.16)
            : (isWarning ? DesignTokens.warning.opacity(0.16) : DesignTokens.mutedTagBackground)

        Text(label)
            .font(.caption2.weight(isWarning ? .semibold : .medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
            .foregroundStyle(fg)
    }
}

public extension View {
    /// Applies tabular monospaced digits for counters, file sizes, and scores.
    func tabularDigits() -> some View {
        self.monospacedDigit()
    }

    /// Prevents toolbar labels and buttons from ever wrapping vertically letter-by-letter or shrinking into `...`.
    func noWrap() -> some View {
        self.lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }

    /// Registers this view's bounds as a live spotlight anchor for the Interactive Walkthrough.
    func coachmarkTarget(_ target: CoachmarkTarget) -> some View {
        self.anchorPreference(key: CoachmarkTargetPreferenceKey.self, value: .bounds) { [target: $0] }
    }

    /// Zero-delay macOS click handler: fires `onSingleClick` immediately (0ms) on click 1,
    /// and `onDoubleClick` on click 2 without waiting `NSEvent.doubleClickInterval` (~0.5s).
    /// When `restoreSelectionOnDoubleClick` is `true` and `onDoubleClick != nil`, click 2
    /// calls `onSingleClick()` once more to undo click 1's toggle before running `onDoubleClick`.
    func instantClick(
        restoreSelectionOnDoubleClick: Bool = true,
        onSingleClick: @escaping () -> Void,
        onDoubleClick: (() -> Void)? = nil
    ) -> some View {
        self.onTapGesture(count: 1) {
            let clicks = NSApp.currentEvent?.clickCount ?? 1
            if clicks >= 2, let onDoubleClick {
                if restoreSelectionOnDoubleClick {
                    onSingleClick()
                }
                onDoubleClick()
            } else {
                onSingleClick()
            }
        }
    }
}

/// Responsive horizontal flow layout that cleanly wraps overflowing toolbar controls onto the next row
/// instead of crushing labels vertically letter-by-letter or shrinking buttons into `...`.
public struct FlowLayout: Layout {
    public var spacing: CGFloat
    public var lineSpacing: CGFloat
    public var alignment: VerticalAlignment

    public init(
        spacing: CGFloat = 8,
        lineSpacing: CGFloat = 6,
        alignment: VerticalAlignment = .center
    ) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
        self.alignment = alignment
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let totalHeight = rows.enumerated().reduce(CGFloat(0)) { partial, pair in
            partial + pair.element.height + (pair.offset > 0 ? lineSpacing : 0)
        }
        let maxRowWidth = rows.map(\.width).max() ?? 0
        let resolvedWidth = maxWidth.isFinite ? max(maxWidth, maxRowWidth) : maxRowWidth
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var currentY = bounds.minY

        for row in rows {
            var currentX = bounds.minX
            for item in row.items {
                let yOffset: CGFloat
                switch alignment {
                case .top:
                    yOffset = 0
                case .bottom:
                    yOffset = row.height - item.size.height
                default:
                    yOffset = (row.height - item.size.height) * 0.5
                }
                item.subview.place(
                    at: CGPoint(x: currentX, y: currentY + yOffset),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: item.size.width, height: item.size.height)
                )
                currentX += item.size.width + spacing
            }
            currentY += row.height + lineSpacing
        }
    }

    private struct RowItem {
        let subview: LayoutSubview
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        guard !subviews.isEmpty else { return [] }
        let limit = maxWidth > 0 ? maxWidth : .infinity
        var rows: [Row] = []
        var current = Row()

        for subview in subviews {
            let idealSize = subview.sizeThatFits(.unspecified)
            let fittedSize: CGSize
            if idealSize.width > limit && limit.isFinite {
                fittedSize = subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
            } else {
                fittedSize = idealSize
            }

            let nextWidth = current.items.isEmpty ? fittedSize.width : (current.width + spacing + fittedSize.width)
            if !current.items.isEmpty && nextWidth > limit {
                rows.append(current)
                current = Row(
                    items: [RowItem(subview: subview, size: fittedSize)],
                    width: fittedSize.width,
                    height: fittedSize.height
                )
            } else {
                current.items.append(RowItem(subview: subview, size: fittedSize))
                current.width = nextWidth
                current.height = max(current.height, fittedSize.height)
            }
        }

        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

/// Live Spotlight targets for the v8.2 Interactive Walkthrough ("Cầm tay chỉ việc").
public enum CoachmarkTarget: String, Hashable, CaseIterable, Sendable {
    case topScanBar
    case librarySearch
    case peopleFaceGrid
    case visualSearchDropzone
    case storageBreakdown
    case junkNonPeopleBar
    case similarControlsBar
    case compressionControls
    case storyAutoPickPanel
}

/// Collects live layout bounds (`Anchor<CGRect>`) of walkthrough targets across the view hierarchy.
public struct CoachmarkTargetPreferenceKey: PreferenceKey {
    public typealias Value = [CoachmarkTarget: Anchor<CGRect>]
    public static var defaultValue: Value { [:] }

    public static func reduce(value: inout Value, nextValue: () -> Value) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Safe RAII wrapper around `NSEvent.addLocalMonitorForEvents` ensuring monitors
/// are ALWAYS removed in `deinit` even if SwiftUI skips `onDisappear` on window teardown.
public final class LocalKeyMonitor {
    private var token: Any?

    public init() {}

    @MainActor
    public func start(handler: @escaping @MainActor (NSEvent) -> Bool) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed: Bool = MainActor.assumeIsolated {
                handler(event)
            }
            return consumed ? nil : event
        }
    }

    @MainActor
    public func stop() {
        if let token {
            NSEvent.removeMonitor(token)
            self.token = nil
        }
    }

    deinit {
        if let token {
            NSEvent.removeMonitor(token)
        }
    }
}
