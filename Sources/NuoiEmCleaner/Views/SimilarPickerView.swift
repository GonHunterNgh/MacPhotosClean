import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

public struct SimilarPickerView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showQuickCleanConfirm = false
    @State private var showBulkDeleteConfirm = false
    @State private var showCriteriaPopover = false
    @State private var keyMonitor: Any?

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !viewModel.hasScannedOnce && !viewModel.isScanning {
                emptyBeforeScan
            } else if viewModel.similarGroups.isEmpty {
                allDoneState
            } else {
                modeAndFilterBar
                Divider()

                switch viewModel.similarViewMode {
                case .allGroups:
                    multiGroupWorkspace
                case .focus:
                    if let group = viewModel.currentGroup {
                        focusGroupHeader(group)
                        Divider()
                        focusMainStage(group)
                        Divider()
                        focusBottomActionBar(group)
                    } else {
                        allDoneState
                    }
                }
            }
        }
        .alert("Dọn nhanh tất cả nhóm ảnh tương tự", isPresented: $showQuickCleanConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Giữ đẹp nhất & Xóa phần còn lại", role: .destructive) {
                Task { await viewModel.quickCleanAllGroups() }
            }
        } message: {
            let summary = viewModel.quickCleanAllSummary
            Text(
                "Tự động giữ lại \(summary.keepCount) ảnh \"Đề xuất đẹp nhất\" (mỗi nhóm 1 ảnh) và chuyển \(summary.deleteCount) ảnh tương tự còn lại (ước tính \(Formatters.fileSize(summary.freedBytes))) vào \"Đã xóa gần đây\" trong Apple Photos?"
            )
        }
        .alert("Xác nhận xóa hàng loạt ảnh trùng", isPresented: $showBulkDeleteConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Chuyển \(viewModel.allGroupsSelectionSummary.deleteCount) ảnh vào Đã xóa gần đây", role: .destructive) {
                Task { await viewModel.deleteAllMarkedDuplicatesAcrossGroups() }
            }
        } message: {
            let summary = viewModel.allGroupsSelectionSummary
            Text(
                "Giữ an toàn \(summary.keptCount) ảnh bạn đang chọn GIỮ và chuyển \(summary.deleteCount) ảnh trùng đã đánh dấu (ước tính giải phóng ~\(Formatters.fileSize(summary.freedBytes))) vào \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày."
            )
        }
        .onAppear {
            installKeyMonitor()
        }
        .onDisappear {
            removeKeyMonitor()
        }
    }

    // MARK: - Top Mode Switcher, Filter Pills, Global Deselect & Criteria Popover

    private var modeAndFilterBar: some View {
        HStack(spacing: 10) {
            Picker("Chế độ xem nhóm tương tự", selection: $viewModel.similarViewMode) {
                ForEach(SimilarViewMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 225)

            if viewModel.similarViewMode == .allGroups {
                Divider()
                    .frame(height: 18)

                HStack(spacing: 6) {
                    ForEach(SimilarGroupFilter.allCases) { filter in
                        let isSelected = viewModel.similarGroupFilter == filter
                        let count = viewModel.similarGroupCount(for: filter)

                        Button {
                            viewModel.similarGroupFilter = filter
                        } label: {
                            HStack(spacing: 4) {
                                Text(filter.rawValue)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                Text("\(count)")
                                    .font(.caption2.bold().monospacedDigit())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        isSelected ? Color.white.opacity(0.24) : Color.secondary.opacity(0.16),
                                        in: Capsule()
                                    )
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                                in: Capsule()
                            )
                            .foregroundStyle(isSelected ? .white : .primary)
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.clear : Color.secondary.opacity(0.22), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer()

            // Hướng B Global Deselect / Reset controls
            if viewModel.similarViewMode == .allGroups {
                Button {
                    viewModel.keepAllAcrossAllGroups()
                } label: {
                    Label("Giữ tất cả (Bỏ xóa)", systemImage: "checkmark.shield")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isPerformingAction)

                Button {
                    viewModel.resetAllGroupsToRecommended()
                } label: {
                    Label("Tự chọn lại đề xuất", systemImage: "sparkles")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isPerformingAction)
            }

            Button {
                showCriteriaPopover.toggle()
            } label: {
                Label("Tiêu chí chọn ảnh?", systemImage: "info.circle")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showCriteriaPopover, arrowEdge: .bottom) {
                ScoringCriteriaPopover()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.background)
    }

    // MARK: - Multi-Group Mode ("Toàn bộ nhóm" — Virtualized Fixed-Height Horizontal Strips)

    private var multiGroupWorkspace: some View {
        let displayedGroups = viewModel.filteredSimilarGroups
        let indexByGroupID: [UUID: Int] = Dictionary(
            uniqueKeysWithValues: viewModel.similarGroups.enumerated().map { ($0.element.id, $0.offset + 1) }
        )

        return VStack(spacing: 0) {
            if displayedGroups.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("Không có nhóm nào khớp bộ lọc \"\(viewModel.similarGroupFilter.rawValue)\"")
                        .font(.headline)
                    Button("Xem tất cả \(viewModel.similarGroups.count) nhóm") {
                        viewModel.similarGroupFilter = .all
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(displayedGroups) { group in
                            multiGroupRowCard(
                                group: group,
                                displayNumber: indexByGroupID[group.id] ?? 1
                            )
                        }
                    }
                    .padding(14)
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }

            Divider()
            multiGroupBottomBar
        }
    }

    @ViewBuilder
    private func multiGroupRowCard(group: SimilarGroup, displayNumber: Int) -> some View {
        let kept = viewModel.keptIDs(for: group)
        let deleteCount = max(0, group.items.count - kept.count)
        let allKeptCurated = viewModel.areAllKeptInCurated(for: group)
        let allKeptInGroup = kept.count >= group.items.count

        VStack(alignment: .leading, spacing: 10) {
            // Group Header with Hướng B per-group controls
            HStack(spacing: 8) {
                Text("Nhóm #\(displayNumber)")
                    .font(.callout.bold().monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)

                Label(
                    Formatters.dateTime(group.captureDate ?? group.items.first?.creationDate),
                    systemImage: "calendar.badge.clock"
                )
                .font(.caption.weight(.medium))

                Text("· \(group.items.count) ảnh")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    Text("Giữ \(kept.count)")
                        .foregroundStyle(.green)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text("Xóa \(deleteCount)")
                        .foregroundStyle(deleteCount > 0 ? .red : .secondary)
                }
                .font(.caption.bold().monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.1), in: Capsule())

                Spacer()

                Button {
                    viewModel.keepAllInGroup(group)
                } label: {
                    Text("Giữ cả nhóm")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(allKeptInGroup || viewModel.isPerformingAction)

                Button {
                    viewModel.resetGroupToRecommended(group)
                } label: {
                    Text("Chỉ giữ đẹp nhất")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isPerformingAction)

                Button {
                    viewModel.openGroupInFocusMode(group)
                } label: {
                    Label("Mở 1 nhóm", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    Task { await viewModel.toggleCuratedForKept(in: group) }
                } label: {
                    Label(
                        allKeptCurated ? "Đã lưu" : "❤️ Lưu ảnh giữ",
                        systemImage: allKeptCurated ? "heart.fill" : "heart"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(.pink)
                .controlSize(.small)
                .disabled(kept.isEmpty || viewModel.isPerformingAction)

                Button {
                    Task { await viewModel.commitGroup(group) }
                } label: {
                    Label("Chốt nhóm này", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(deleteCount > 0 ? .green : .accentColor)
                .controlSize(.small)
                .disabled(viewModel.isPerformingAction)
            }

            // Fixed-height horizontal LazyHStack so outer LazyVStack truly virtualizes visible rows!
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(group.items) { item in
                        SimilarPhotoTileView(
                            item: item,
                            isKept: kept.contains(item.id),
                            isRecommended: item.id == group.recommendedKeepID,
                            inCurated: viewModel.isInCurated(item.id),
                            viewModel: viewModel,
                            onTap: { shiftPressed in
                                viewModel.handleSimilarTileClick(
                                    photoID: item.id,
                                    in: group,
                                    shiftPressed: shiftPressed
                                )
                            },
                            onDoubleTap: {
                                viewModel.previewPhoto = item
                            },
                            onToggleCurated: {
                                Task { await viewModel.toggleCurated(photoID: item.id) }
                            },
                            onSearchSimilar: {
                                Task { await viewModel.searchSimilar(toAssetID: item.id) }
                            },
                            onSendToCompression: {
                                viewModel.sendToCompression(assetIDs: [item.id])
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 225)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Sticky Bottom Bulk Action Bar ("Toàn bộ nhóm")

    private var multiGroupBottomBar: some View {
        let summary = viewModel.allGroupsSelectionSummary

        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Label("Đang giữ: \(summary.keptCount) ảnh", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.green)

                Text("·")
                    .foregroundStyle(.secondary)

                Label("Đánh dấu xóa: \(summary.deleteCount) ảnh", systemImage: "trash.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(summary.deleteCount > 0 ? .red : .secondary)

                if summary.freedBytes > 0 {
                    Text("(ước tính giải phóng ~\(Formatters.fileSize(summary.freedBytes)))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                Task { await viewModel.addAllKeptPhotosToCurated() }
            } label: {
                Label("❤️ Thêm tất cả ảnh giữ vào QuaTangEm", systemImage: "heart.fill")
                    .font(.callout.weight(.medium))
            }
            .buttonStyle(.bordered)
            .tint(.pink)
            .disabled(summary.keptCount == 0 || viewModel.isPerformingAction)

            Button {
                showBulkDeleteConfirm = true
            } label: {
                Label(
                    "Xóa tất cả \(summary.deleteCount) ảnh trùng đã đánh dấu",
                    systemImage: "trash.fill"
                )
                .font(.callout.weight(.bold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(summary.deleteCount == 0 || viewModel.isPerformingAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Focus Mode ("Từng nhóm") Header & Navigator

    @ViewBuilder
    private func focusGroupHeader(_ group: SimilarGroup) -> some View {
        let kept = viewModel.keptIDs(for: group)
        let deleteCount = max(0, group.items.count - kept.count)
        let totalDenominator = max(viewModel.totalGroupsAtScanStart, viewModel.similarGroups.count)
        let progressFraction: Double = totalDenominator > 0
            ? min(1.0, Double(viewModel.resolvedGroupsCount) / Double(totalDenominator))
            : 0

        VStack(spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Button {
                        viewModel.previousGroup()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)
                    .help("Nhóm trước (←)")

                    Text("Nhóm \(viewModel.currentGroupIndex + 1) / \(viewModel.similarGroups.count)")
                        .font(.headline.monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())

                    Button {
                        viewModel.nextGroup()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)
                    .help("Nhóm sau (→)")
                }

                Divider()
                    .frame(height: 18)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Label(
                            Formatters.dateTime(group.captureDate ?? group.items.first?.creationDate),
                            systemImage: "calendar.badge.clock"
                        )
                        .font(.callout.weight(.medium))

                        Text("· \(group.items.count) ảnh tương tự")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Text("Giữ \(kept.count)")
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text("Sẽ xóa \(deleteCount)")
                            .font(.caption.bold())
                            .foregroundStyle(deleteCount > 0 ? .red : .secondary)
                        if viewModel.resolvedGroupsCount > 0 {
                            Text("· Đã xử lý \(viewModel.resolvedGroupsCount)/\(totalDenominator) nhóm")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                Button("Giữ cả nhóm") {
                    viewModel.keepAllInGroup(group)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    showQuickCleanConfirm = true
                } label: {
                    Label("Dọn nhanh tất cả nhóm", systemImage: "bolt.fill")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .controlSize(.small)
                .disabled(viewModel.similarGroups.isEmpty || viewModel.isPerformingAction)
            }

            HStack(spacing: 14) {
                ProgressView(value: progressFraction)
                    .progressViewStyle(.linear)
                    .tint(.green)
                    .frame(maxWidth: 240)

                HStack(spacing: 10) {
                    shortcutHint(key: "1–9", label: "Giữ/Xóa")
                    shortcutHint(key: "Enter", label: "Chốt nhóm")
                    shortcutHint(key: "H", label: "❤️ QuaTangEm")
                    shortcutHint(key: "←/→", label: "Bỏ qua")
                    shortcutHint(key: "Space", label: "Xem lớn")
                }

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.background)
    }

    private func shortcutHint(key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.caption2.bold().monospaced())
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Focus Mode Main Stage (Side-by-Side Cards)

    @ViewBuilder
    private func focusMainStage(_ group: SimilarGroup) -> some View {
        GeometryReader { geo in
            if group.items.count <= 4 {
                HStack(spacing: 14) {
                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                        similarPhotoCard(
                            item: item,
                            index: index,
                            group: group,
                            cardHeight: max(280, geo.size.height - 28)
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(14)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(spacing: 14) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                            similarPhotoCard(
                                item: item,
                                index: index,
                                group: group,
                                cardHeight: max(280, geo.size.height - 40)
                            )
                            .frame(width: 310)
                        }
                    }
                    .padding(14)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func similarPhotoCard(
        item: PhotoItem,
        index: Int,
        group: SimilarGroup,
        cardHeight: CGFloat
    ) -> some View {
        let isKept = viewModel.isKept(item.id, in: group)
        let isRecommended = item.id == group.recommendedKeepID
        let inCurated = viewModel.isInCurated(item.id)
        let isHighlighted = viewModel.highlightedPhotoIndex == index
        let tags = Array((item.scoreBreakdown?.summaryTags ?? []).prefix(3))

        VStack(spacing: 0) {
            ZStack {
                Color.black.opacity(0.92)

                PhotoThumbnailView(
                    assetID: item.id,
                    targetSize: CGSize(width: 720, height: 720),
                    contentMode: .fit,
                    viewModel: viewModel
                )
                .opacity(isKept ? 1.0 : 0.42)

                if !isKept {
                    Color.red.opacity(0.10)
                        .allowsHitTesting(false)
                }

                VStack {
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(index + 1)")
                            .font(.callout.bold().monospacedDigit())
                            .frame(width: 26, height: 26)
                            .background(
                                isKept ? Color.green : Color.black.opacity(0.75),
                                in: Circle()
                            )
                            .foregroundStyle(.white)

                        Label(
                            isKept ? "GIỮ" : "Sẽ xóa",
                            systemImage: isKept ? "checkmark.circle.fill" : "trash.fill"
                        )
                        .font(.caption.bold())
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(isKept ? Color.green : Color.red, in: Capsule())
                        .foregroundStyle(.white)

                        Spacer()

                        HStack(spacing: 5) {
                            qualityBadge(for: item)
                            ScoreInfoButton(photo: item, isRecommended: isRecommended)
                        }
                    }
                    .padding(10)

                    Spacer()

                    HStack(alignment: .bottom, spacing: 8) {
                        if isRecommended {
                            Text("⭐ Đề xuất đẹp nhất")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.amberBadge, in: Capsule())
                                .foregroundStyle(.black)
                        }

                        Spacer()

                        Button {
                            Task { await viewModel.toggleCurated(photoID: item.id) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: inCurated ? "heart.fill" : "heart")
                                    .font(.caption.bold())
                                Text("QuaTangEm")
                                    .font(.caption2.bold())
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                inCurated ? Color.pink : Color.black.opacity(0.68),
                                in: Capsule()
                            )
                            .foregroundStyle(.white)
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(0.25), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help(inCurated ? "Bỏ ảnh này khỏi album QuaTangEm" : "Thêm ảnh này vào album QuaTangEm")

                        Button {
                            viewModel.highlightedPhotoIndex = index
                            viewModel.previewComparisonGroup = group
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.caption.bold())
                                .padding(7)
                                .background(.black.opacity(0.72), in: Circle())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .help("So sánh độ phân giải cao")
                    }
                    .padding(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                let shiftPressed = NSEvent.modifierFlags.contains(.shift)
                viewModel.handleSimilarTileClick(photoID: item.id, in: group, shiftPressed: shiftPressed)
            }

            VStack(alignment: .leading, spacing: 6) {
                if !tags.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(tags, id: \.self) { tag in
                            SummaryTagPill(tag: tag)
                        }
                        Spacer(minLength: 0)
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("\(item.pixelWidth) × \(item.pixelHeight)")
                                .font(.caption.bold().monospacedDigit())
                            Text("·")
                                .foregroundStyle(.secondary)
                            Text(Formatters.fileSize(item.estimatedFileSize))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Text(Formatters.timeOnly(item.creationDate))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if item.hasFaces {
                                Label("Khuôn mặt", systemImage: "face.smiling")
                                    .font(.caption2)
                                    .foregroundStyle(.blue)
                            }
                            if item.isFavorite {
                                Label("Yêu thích", systemImage: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.yellow)
                            }
                        }
                    }

                    Spacer()

                    Text(isKept ? "Bấm để bỏ giữ" : "Bấm để giữ")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(nsColor: .controlBackgroundColor))
            .contentShape(Rectangle())
            .onTapGesture {
                let shiftPressed = NSEvent.modifierFlags.contains(.shift)
                viewModel.handleSimilarTileClick(photoID: item.id, in: group, shiftPressed: shiftPressed)
            }
        }
        .frame(height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isKept ? Color.green : Color.red.opacity(0.65),
                    lineWidth: isKept ? 3.5 : 2
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    isHighlighted ? Color.accentColor.opacity(0.7) : Color.clear,
                    lineWidth: 1.5
                )
                .padding(-3)
        )
        .contextMenu {
            Button("Xem lớn") { viewModel.previewPhoto = item }
            if !item.isVideo {
                Button("🔍 Tìm ảnh tương tự") {
                    Task { await viewModel.searchSimilar(toAssetID: item.id) }
                }
            }
            Button("❤️ Thêm / Bỏ khỏi QuaTangEm") {
                Task { await viewModel.toggleCurated(photoID: item.id) }
            }
            Button("🗜 Đưa sang Nén & Tiết kiệm") {
                viewModel.sendToCompression(assetIDs: [item.id])
            }
        }
    }

    private func qualityBadge(for item: PhotoItem) -> some View {
        let scorePercent = Int((min(max(item.qualityScore, 0), 1) * 100).rounded())
        return HStack(spacing: 4) {
            Image(systemName: "sparkles")
                .font(.caption2)
            Text("\(scorePercent) điểm")
                .font(.caption2.bold().monospacedDigit())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.black.opacity(0.72), in: Capsule())
        .foregroundStyle(.white)
    }

    // MARK: - Focus Mode Bottom Action Bar

    @ViewBuilder
    private func focusBottomActionBar(_ group: SimilarGroup) -> some View {
        let kept = viewModel.keptIDs(for: group)
        let deleteCount = max(0, group.items.count - kept.count)
        let allKeptCurated = viewModel.areAllKeptInCurated(for: group)

        HStack(spacing: 12) {
            Button {
                viewModel.previousGroup()
            } label: {
                Label("Nhóm trước (←)", systemImage: "arrow.left")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)

            Button {
                viewModel.nextGroup()
            } label: {
                Label("Bỏ qua (→)", systemImage: "arrow.right")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)

            Button {
                viewModel.openQuickLookForHighlightedPhoto()
            } label: {
                Label("Xem lớn (Space)", systemImage: "eye")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button {
                Task { await viewModel.toggleCuratedForCurrentGroupKept() }
            } label: {
                Label(
                    allKeptCurated ? "Đã lưu vào QuaTangEm (H)" : "❤️ Thêm ảnh giữ vào QuaTangEm (H)",
                    systemImage: allKeptCurated ? "heart.fill" : "heart"
                )
                .font(.callout.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(.pink)
            .disabled(kept.isEmpty || viewModel.isPerformingAction)

            Button {
                Task { await viewModel.commitCurrentGroup() }
            } label: {
                let title: String = {
                    if deleteCount == 0 {
                        return "Chốt nhóm này · Giữ tất cả (Enter)"
                    } else if kept.isEmpty {
                        return "Chốt nhóm này · Xóa cả \(deleteCount) ảnh (Enter)"
                    } else {
                        return "Chốt nhóm này · Giữ \(kept.count), Xóa \(deleteCount) (Enter)"
                    }
                }()
                Label(title, systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.bold))
            }
            .buttonStyle(.borderedProminent)
            .tint(deleteCount > 0 ? .green : .accentColor)
            .controlSize(.large)
            .disabled(viewModel.isPerformingAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Empty & Done States

    private var emptyBeforeScan: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Chọn ảnh tương tự siêu tốc")
                .font(.title3.weight(.semibold))
            Text("Quét thư viện để tự động gom nhóm các ảnh chụp liên tiếp hoặc giống nhau, phân tích khuôn mặt & độ mở mắt, rồi chọn hàng loạt trên toàn bộ nhóm hoặc duyệt từng nhóm bằng bàn phím.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)
            Button("Quét ngay") {
                viewModel.startScan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var allDoneState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "party.popper.fill")
                .font(.system(size: 52))
                .foregroundStyle(.green)
            Text(viewModel.resolvedGroupsCount > 0 ? "Đã hoàn tất tất cả nhóm ảnh tương tự!" : "Không tìm thấy nhóm ảnh tương tự")
                .font(.title2.weight(.bold))

            if viewModel.deletedCountThisSession > 0 {
                Text(
                    "Phiên này đã dọn \(viewModel.deletedCountThisSession) ảnh · Tiết kiệm ~\(Formatters.fileSize(viewModel.freedBytesThisSession))."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            } else {
                Text("Bạn có thể thử chỉnh độ nhạy sang \"Rộng (cùng bối cảnh)\" hoặc bật \"Gom trùng khác ngày\" rồi quét lại.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    viewModel.selectedTab = .curated
                } label: {
                    Label("Mở Album QuaTangEm (\(viewModel.curatedAssetIDs.count))", systemImage: "heart.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)

                Button("Quét lại") {
                    viewModel.startScan()
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Keyboard Shortcut Monitor (Focus mode: 1-9, Enter, H, ←/→, Space)

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed: Bool = MainActor.assumeIsolated {
                handleKeyEvent(event)
            }
            return consumed ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// Returns `true` when the key event was handled and should be consumed.
    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard viewModel.selectedTab == .similar else { return false }
        guard event.window?.isKeyWindow == true, NSApp.modalWindow == nil else { return false }
        guard !(event.window?.firstResponder is NSTextView) else { return false }
        guard !showQuickCleanConfirm, !showBulkDeleteConfirm, viewModel.errorAlertMessage == nil else { return false }
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }

        if viewModel.previewPhoto != nil {
            if event.keyCode == 49 {
                viewModel.previewPhoto = nil
                return true
            }
            return false
        }

        guard event.window?.sheetParent == nil,
              event.window?.attachedSheet == nil,
              event.window?.parent == nil else { return false }
        guard !showCriteriaPopover else { return false }

        if viewModel.previewComparisonGroup != nil {
            return false
        }

        guard viewModel.similarViewMode == .focus else { return false }
        guard viewModel.currentGroup != nil else { return false }

        let chars = (event.charactersIgnoringModifiers ?? "").lowercased()

        if chars.count == 1, let digit = Int(chars), (1...9).contains(digit) {
            viewModel.toggleKeepByNumber(digit)
            return true
        }

        if event.keyCode == 36 || event.keyCode == 76 {
            if !viewModel.isPerformingAction {
                Task { await viewModel.commitCurrentGroup() }
            }
            return true
        }

        if chars == "h" {
            if !viewModel.isPerformingAction {
                Task { await viewModel.toggleCuratedForCurrentGroupKept() }
            }
            return true
        }

        if event.keyCode == 124 {
            viewModel.nextGroup()
            return true
        }

        if event.keyCode == 123 {
            viewModel.previousGroup()
            return true
        }

        if event.keyCode == 49 {
            viewModel.openQuickLookForHighlightedPhoto()
            return true
        }

        return false
    }
}

// MARK: - Isolated Equatable Tile for Virtualized Multi-Group Strip (Anti-Lag: No shadow, No animation, 240x240)

private struct SimilarPhotoTileView: View, Equatable {
    let item: PhotoItem
    let isKept: Bool
    let isRecommended: Bool
    let inCurated: Bool
    let viewModel: AppViewModel
    let onTap: (Bool) -> Void
    let onDoubleTap: () -> Void
    let onToggleCurated: () -> Void
    let onSearchSimilar: () -> Void
    let onSendToCompression: () -> Void

    nonisolated static func == (lhs: SimilarPhotoTileView, rhs: SimilarPhotoTileView) -> Bool {
        lhs.item == rhs.item
            && lhs.isKept == rhs.isKept
            && lhs.isRecommended == rhs.isRecommended
            && lhs.inCurated == rhs.inCurated
    }

    var body: some View {
        let scorePercent = Int((min(max(item.qualityScore, 0), 1) * 100).rounded())
        let tags = Array((item.scoreBreakdown?.summaryTags ?? []).prefix(2))

        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.black.opacity(0.88)

                PhotoThumbnailView(
                    assetID: item.id,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(width: 185, height: 155)
                .clipped()
                .opacity(isKept ? 1.0 : 0.42)

                if !isKept {
                    Color.red.opacity(0.12)
                        .allowsHitTesting(false)
                }

                VStack {
                    HStack(alignment: .top, spacing: 4) {
                        Label(
                            isKept ? "GIỮ" : "Sẽ xóa",
                            systemImage: isKept ? "checkmark.circle.fill" : "trash.fill"
                        )
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(isKept ? Color.green : Color.red, in: Capsule())
                        .foregroundStyle(.white)

                        Spacer()

                        HStack(spacing: 3) {
                            Text("\(scorePercent)đ")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.74), in: Capsule())
                                .foregroundStyle(.white)

                            ScoreInfoButton(photo: item, isRecommended: isRecommended)
                        }
                    }
                    .padding(6)

                    Spacer()

                    HStack(alignment: .bottom, spacing: 4) {
                        if isRecommended {
                            Text("⭐ Đề xuất")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.amberBadge, in: Capsule())
                                .foregroundStyle(.black)
                        }

                        Spacer()

                        Button(action: onToggleCurated) {
                            Image(systemName: inCurated ? "heart.fill" : "heart")
                                .font(.caption2.bold())
                                .padding(5)
                                .background(
                                    inCurated ? Color.pink : Color.black.opacity(0.68),
                                    in: Circle()
                                )
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .help(inCurated ? "Bỏ khỏi QuaTangEm" : "Thêm vào QuaTangEm")
                    }
                    .padding(6)
                }
            }
            .frame(width: 185, height: 155)
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: onDoubleTap)
            .onTapGesture(count: 1) {
                onTap(NSEvent.modifierFlags.contains(.shift))
            }

            VStack(alignment: .leading, spacing: 3) {
                if !tags.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(tags, id: \.self) { tag in
                            SummaryTagPill(tag: tag)
                        }
                    }
                } else if item.scoreBreakdown?.hasClosedEyes == true {
                    SummaryTagPill(tag: "⚠️ Nhắm mắt")
                }

                HStack {
                    Text(Formatters.fileSize(item.estimatedFileSize))
                        .font(.caption2.bold().monospacedDigit())
                    Spacer()
                    if item.pixelWidth > 0 && item.pixelHeight > 0 {
                        Text("\(item.pixelWidth)×\(item.pixelHeight)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(width: 185, height: 64, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor))
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: onDoubleTap)
            .onTapGesture(count: 1) {
                onTap(NSEvent.modifierFlags.contains(.shift))
            }
        }
        .frame(width: 185, height: 219)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(
                    isKept ? Color.green : Color.red.opacity(0.65),
                    lineWidth: isKept ? 3 : 1.75
                )
        )
        .contextMenu {
            Button("Xem lớn", action: onDoubleTap)
            if !item.isVideo {
                Button("🔍 Tìm ảnh tương tự", action: onSearchSimilar)
            }
            Button(inCurated ? "💔 Bỏ khỏi QuaTangEm" : "❤️ Thêm vào QuaTangEm", action: onToggleCurated)
            Button("🗜 Đưa sang Nén & Tiết kiệm", action: onSendToCompression)
        }
    }
}

private struct SummaryTagPill: View {
    let tag: String

    var body: some View {
        let isWarning = tag.contains("⚠️")
            || tag.localizedCaseInsensitiveContains("nhắm mắt")
            || tag.localizedCaseInsensitiveContains("mờ")
            || tag.localizedCaseInsensitiveContains("thiếu sáng")
            || tag.localizedCaseInsensitiveContains("cháy sáng")
            || tag.localizedCaseInsensitiveContains("tối")

        let isSevere = tag.localizedCaseInsensitiveContains("nhắm mắt")
            || tag.localizedCaseInsensitiveContains("mờ mặt")

        let fg: Color = isSevere ? .red : (isWarning ? .orange : .teal)
        let bg: Color = isSevere ? Color.red.opacity(0.16) : (isWarning ? Color.orange.opacity(0.16) : Color.teal.opacity(0.14))

        Text(tag)
            .font(.caption2.weight(isWarning ? .bold : .medium))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
            .foregroundStyle(fg)
    }
}

// MARK: - Per-Photo Score Breakdown Popover Button

private struct ScoreInfoButton: View {
    let photo: PhotoItem
    let isRecommended: Bool

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle.fill")
                .font(.caption2)
                .padding(4)
                .background(.black.opacity(0.72), in: Circle())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .help("Xem chi tiết điểm chất lượng AI")
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            PhotoScoreBreakdownPopover(photo: photo, isRecommended: isRecommended)
        }
    }
}

private struct PhotoScoreBreakdownPopover: View {
    let photo: PhotoItem
    let isRecommended: Bool

    var body: some View {
        let totalScore = Int((min(max(photo.qualityScore, 0), 1) * 100).rounded())
        let breakdown = photo.scoreBreakdown

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chi tiết điểm AI")
                        .font(.headline)
                    if isRecommended {
                        Text("⭐ Được đề xuất là ảnh đẹp nhất nhóm")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer()
                Text("\(totalScore)đ")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(totalScore >= 70 ? .green : (totalScore >= 45 ? .orange : .red))
            }

            Divider()

            if let b = breakdown {
                VStack(alignment: .leading, spacing: 8) {
                    metricRow(label: "Thẩm mỹ AI", value: b.aestheticNorm, tint: .purple)

                    if let faceQ = b.faceQualityNorm {
                        metricRow(
                            label: "Chất lượng khuôn mặt (\(max(1, b.faceCount)) mặt)",
                            value: faceQ,
                            tint: .blue
                        )
                    }

                    if let faceSharp = b.faceSharpnessNorm {
                        metricRow(label: "Độ nét vùng mặt", value: faceSharp, tint: .cyan)
                    }

                    if let eyes = b.eyesOpenScore {
                        metricRow(
                            label: b.hasClosedEyes ? "Độ mở mắt (⚠️ Nhắm mắt)" : "Độ mở mắt",
                            value: eyes,
                            tint: b.hasClosedEyes ? .red : .green
                        )
                    }

                    metricRow(label: "Độ nét tổng thể", value: b.sharpnessNorm, tint: .teal)
                    metricRow(
                        label: "Độ phân giải (\(photo.pixelWidth)×\(photo.pixelHeight))",
                        value: b.resolutionNorm,
                        tint: .indigo
                    )
                }

                if b.exposurePenalty > 0.01 {
                    HStack(spacing: 6) {
                        Image(systemName: "sun.max.trianglebadge.exclamationmark")
                            .foregroundStyle(.orange)
                        Text("Trừ điểm phơi sáng: -\(Int((b.exposurePenalty * 100).rounded()))đ")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                if !b.summaryTags.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Lý do đánh giá:")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(b.summaryTags, id: \.self) { tag in
                                SummaryTagPill(tag: tag)
                            }
                        }
                    }
                }
            } else {
                Text("Ảnh này chưa có phân tích chi tiết tầng 2.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if photo.isFavorite {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                    Text("Đã đánh dấu Yêu thích trong Apple Photos (ưu tiên khi hòa điểm).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func metricRow(label: String, value: Double, tint: Color) -> some View {
        let clamped = min(max(value, 0), 1)
        let percent = Int((clamped * 100).rounded())

        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.caption)
                Spacer()
                Text("\(percent)%")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: clamped)
                .progressViewStyle(.linear)
                .tint(tint)
        }
    }
}

// MARK: - Scoring Criteria Popover ("Tiêu chí chọn ảnh?")

private struct ScoringCriteriaPopover: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .foregroundStyle(Color.accentColor)
                Text("Tiêu chí chọn ảnh đẹp nhất (Apple Vision)")
                    .font(.headline)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("1. Ảnh chân dung / có khuôn mặt")
                    .font(.callout.bold())
                Text("• Thẩm mỹ AI: 30% · Chất lượng khuôn mặt: 25%\n• Độ nét riêng vùng mặt: 20% · Độ mở mắt (EAR): 15%\n• Độ phân giải: 10%\n• Trừ nặng -25đ nếu nhắm mắt (⚠️) hoặc phơi sáng quá tối/cháy sáng; luôn ưu tiên ảnh mở mắt khi điểm gần nhau.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("2. Ảnh phong cảnh / không có mặt")
                    .font(.callout.bold())
                Text("• Thẩm mỹ AI: 50% · Độ nét tổng thể: 35% · Độ phân giải: 15%\n• Trừ điểm nếu ảnh quá tối, cháy sáng hoặc rung mờ.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("3. Tối ưu 2 tầng + Cache SQLite siêu nhẹ")
                    .font(.callout.bold())
                Text("• Tầng 1 quét nhanh ở 299px để gom nhóm & phân loại chủ đề/người.\n• Tầng 2 chỉ soi kỹ khuôn mặt & độ mở mắt (512px) cho ảnh nằm trong nhóm trùng lặp.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 390)
    }
}
