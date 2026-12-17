import SwiftUI
@preconcurrency import AppKit

/// Shared visual tokens for MacPhotosClean (Operate mode: calm, native macOS surfaces, restrained chrome).
public enum DesignTokens {
    // MARK: - Layered Surfaces
    public static let canvasBackground = Color(nsColor: .windowBackgroundColor)
    public static let panelBackground = Color(nsColor: .controlBackgroundColor)
    public static let elevatedBackground = Color(nsColor: .underPageBackgroundColor)
    public static let hairline = Color(nsColor: .separatorColor).opacity(0.6)

    // MARK: - Unified Radii
    public static let cardRadius: CGFloat = 8
    public static let controlRadius: CGFloat = 6
    public static let tagRadius: CGFloat = 5

    // MARK: - Restrained Semantic Accents
    public static let accent = Color.accentColor
    public static let keep = Color(red: 0.16, green: 0.62, blue: 0.34)
    public static let destructive = Color(red: 0.82, green: 0.24, blue: 0.24)
    public static let warning = Color(red: 0.80, green: 0.50, blue: 0.10)
    public static let favorite = Color(red: 0.84, green: 0.26, blue: 0.42)
    public static let mutedTagBackground = Color.secondary.opacity(0.11)

    // MARK: - Spacing & Sizing
    public static let barHorizontalPadding: CGFloat = 16
    public static let barVerticalPadding: CGFloat = 9
    public static let gridSpacing: CGFloat = 10
    public static let thumbnailTargetSize = CGSize(width: 240, height: 240)

    /// Strips any decorative emoji symbols so UI pills stay clean and quiet.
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

/// Quiet, flat text-only filter chip matching native macOS restraint.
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
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                if let count {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isSelected ? DesignTokens.accent : DesignTokens.panelBackground,
                in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
            )
            .foregroundStyle(isSelected ? .white : .primary)
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                    .stroke(isSelected ? Color.clear : DesignTokens.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// Quiet neutral placeholder for thumbnails while decoding (no spinning ProgressView on every cell).
public struct QuietSkeletonTile: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(DesignTokens.panelBackground)
            .overlay(
                Rectangle()
                    .fill(Color.primary.opacity(0.035))
            )
    }
}

/// Quiet text-only tag badge for AI quality signals.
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
            : (isWarning ? DesignTokens.warning : .secondary)
        let bg: Color = isSevere
            ? DesignTokens.destructive.opacity(0.12)
            : (isWarning ? DesignTokens.warning.opacity(0.12) : DesignTokens.mutedTagBackground)

        Text(label)
            .font(.caption2.weight(isWarning ? .semibold : .regular))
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
}
