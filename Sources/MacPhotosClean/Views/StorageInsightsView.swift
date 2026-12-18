import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct StorageInsightsView: View {
    @Bindable public var viewModel: AppViewModel

    private let heaviestColumns = [
        GridItem(.adaptive(minimum: 195, maximum: 235), spacing: DesignTokens.gridSpacing)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let breakdown = viewModel.storageBreakdown, breakdown.totalScannedBytes > 0 || !breakdown.topHeaviest.isEmpty {
                headerSummaryBar(breakdown)
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Category breakdown section
                        VStack(alignment: .leading, spacing: 10) {
                            StudioSectionHeader(viewModel.t("Phân bố dung lượng theo nhóm", "Storage Breakdown by Category"))

                            VStack(spacing: 8) {
                                ForEach(breakdown.categories) { stat in
                                    StorageCategoryBarRow(
                                        stat: stat,
                                        title: L10n.storageCategoryTitle(stat, lang: viewModel.appLanguage),
                                        totalBytes: max(1, breakdown.totalScannedBytes),
                                        itemWord: viewModel.t("mục", "items"),
                                        actionLabel: viewModel.t("Mở xem", "Inspect")
                                    ) {
                                        viewModel.jumpToStorageCategory(stat.id)
                                    }
                                }
                            }
                        }
                        .coachmarkTarget(.storageBreakdown)

                        // Top 20 heaviest files
                        if !breakdown.topHeaviest.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    StudioSectionHeader(viewModel.t("Top 20 tệp nặng nhất", "Top 20 Largest Files"))
                                    Spacer()
                                    Text(
                                        viewModel.t(
                                            "Bấm Nén để chuyển sang Nén & Tiết kiệm",
                                            "Click Compress to optimize in Compression"
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(DesignTokens.secondaryText)
                                }

                                LazyVGrid(columns: heaviestColumns, spacing: DesignTokens.gridSpacing) {
                                    ForEach(Array(breakdown.topHeaviest.enumerated()), id: \.element.id) { index, item in
                                        HeaviestFileCard(
                                            rank: index + 1,
                                            item: item,
                                            fileSizeBytes: viewModel.exactFileSize(for: item),
                                            previewLabel: viewModel.t("Xem lớn", "Preview"),
                                            compressLabel: viewModel.t("Nén", "Compress"),
                                            canCompress: !viewModel.isFolderScope,
                                            viewModel: viewModel
                                        )
                                        .equatable()
                                    }
                                }
                            }
                        }
                    }
                    .padding(DesignTokens.barHorizontalPadding)
                }
                .background(DesignTokens.canvasBackground)
            } else {
                emptyState
            }
        }
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Header Summary Band

    private func headerSummaryBar(_ breakdown: StorageBreakdown) -> some View {
        FlowLayout(spacing: 12, lineSpacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.t("Phân tích dung lượng", "Storage Insights"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .noWrap()
                Text(
                    viewModel.t(
                        "Tổng hợp từ \(viewModel.allPhotos.count) ảnh & video đã quét.",
                        "Analysis across \(viewModel.allPhotos.count) scanned items."
                    )
                )
                .font(.caption)
                .foregroundStyle(DesignTokens.secondaryText)
                .tabularDigits()
                .noWrap()
            }

            kpiBlock(
                label: viewModel.t("Tổng dung lượng đã quét", "Total Scanned"),
                value: Formatters.fileSize(breakdown.totalScannedBytes),
                tint: DesignTokens.primaryText
            )

            kpiBlock(
                label: viewModel.t("Ước tính có thể giải phóng", "Estimated Reclaimable"),
                value: Formatters.fileSize(breakdown.reclaimableBytes),
                tint: breakdown.reclaimableBytes > 0 ? DesignTokens.keep : DesignTokens.secondaryText
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 12)
        .background(DesignTokens.panelBackground)
    }

    private func kpiBlock(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(DesignTokens.secondaryText)
                .noWrap()
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(tint)
                .tabularDigits()
                .noWrap()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(DesignTokens.hairline, lineWidth: 1)
        )
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(viewModel.t("Chưa có dữ liệu phân tích dung lượng", "No Storage Insights Yet"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignTokens.primaryText)
            Text(
                viewModel.t(
                    "Bấm \"Quét ngay\" ở thanh trên để thống kê dung lượng Video nặng, Live Photos, Screenshots, Ảnh trùng và Top 20 tệp nặng nhất.",
                    "Click \"Scan Now\" above to analyze heavy videos, Live Photos, screenshots, duplicates, and your Top 20 largest files."
                )
            )
            .font(.callout)
            .foregroundStyle(DesignTokens.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)
            if !viewModel.isScanning {
                Button(L10n.scanNow(viewModel.appLanguage)) {
                    viewModel.startScan()
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coachmarkTarget(.storageBreakdown)
    }
}

// MARK: - Horizontal Category Bar Row

private struct StorageCategoryBarRow: View {
    let stat: StorageCategoryStat
    let title: String
    let totalBytes: Int64
    let itemWord: String
    let actionLabel: String
    let onSelect: () -> Void

    private var fraction: Double {
        guard totalBytes > 0, stat.bytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(stat.bytes) / Double(totalBytes)))
    }

    private var barTint: Color {
        switch stat.colorKey {
        case "videos", "purple":
            return DesignTokens.accentViolet
        case "livePhotos", "warning", "amber", "orange":
            return DesignTokens.warning
        case "screenshots", "accent", "blue":
            return DesignTokens.accent
        case "duplicates", "destructive", "red":
            return DesignTokens.destructive
        case "raw", "keep", "green":
            return DesignTokens.keep
        default:
            return DesignTokens.secondaryText
        }
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(barTint)
                        .frame(width: 9, height: 9)

                    Text(title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(DesignTokens.primaryText)

                    StudioBadge("\(stat.count) \(itemWord)", tint: barTint)

                    Spacer()

                    Text(Formatters.fileSize(stat.bytes))
                        .font(.callout.weight(.bold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .tabularDigits()

                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .frame(width: 38, alignment: .trailing)
                        .tabularDigits()

                    Text(actionLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.accent)
                }

                GeometryReader { geo in
                    let fullWidth = max(1, geo.size.width)
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(DesignTokens.mutedTagBackground)
                            .frame(height: 7)

                        RoundedRectangle(cornerRadius: 4)
                            .fill(barTint)
                            .frame(width: stat.bytes > 0 ? max(4, fullWidth * fraction) : 0, height: 7)
                    }
                }
                .frame(height: 7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                    .stroke(DesignTokens.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Top 20 Heaviest File Card (Isolated Equatable, Zero Shadow)

private struct HeaviestFileCard: View, Equatable {
    let rank: Int
    let item: PhotoItem
    let fileSizeBytes: Int64
    let previewLabel: String
    let compressLabel: String
    let canCompress: Bool
    let viewModel: AppViewModel

    nonisolated static func == (lhs: HeaviestFileCard, rhs: HeaviestFileCard) -> Bool {
        lhs.rank == rhs.rank
            && lhs.item == rhs.item
            && lhs.fileSizeBytes == rhs.fileSizeBytes
            && lhs.previewLabel == rhs.previewLabel
            && lhs.compressLabel == rhs.compressLabel
            && lhs.canCompress == rhs.canCompress
    }

    private var typeBadge: String {
        if item.isVideo {
            return "Video \(Formatters.duration(item.duration))"
        } else if item.isRAW {
            return "RAW"
        } else if item.isLivePhoto {
            return "LIVE"
        } else {
            return "Photo"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: item.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 145)
                .frame(maxWidth: .infinity)
                .clipped()

                HStack {
                    Text(String(format: "#%02d", rank))
                        .font(.caption2.weight(.bold))
                        .tabularDigits()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)

                    Spacer()

                    Text(typeBadge)
                        .font(.caption2.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)
                }
                .padding(7)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(Formatters.fileSize(fileSizeBytes))
                        .font(.callout.weight(.bold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .tabularDigits()
                    Spacer()
                    Text(Formatters.dateOnly(item.creationDate))
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .tabularDigits()
                }

                HStack(spacing: 6) {
                    Button(previewLabel) {
                        viewModel.previewPhoto = item
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    if canCompress {
                        Button(compressLabel) {
                            viewModel.sendToCompression(assetIDs: [item.id])
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(DesignTokens.cardSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(DesignTokens.hairline, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .instantClick(
            restoreSelectionOnDoubleClick: false,
            onSingleClick: {},
            onDoubleClick: {
                viewModel.previewPhoto = item
            }
        )
    }
}
