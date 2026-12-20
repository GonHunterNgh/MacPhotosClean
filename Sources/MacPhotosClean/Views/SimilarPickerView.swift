import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct SimilarPickerView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showQuickCleanConfirm = false
    @State private var showBulkDeleteConfirm = false
    @State private var showCriteriaPopover = false
    @State private var keyMonitor = LocalKeyMonitor()

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !viewModel.hasScannedOnce && !viewModel.isScanning {
                similarityDetectionBar
                    .coachmarkTarget(.similarControlsBar)
                Divider()
                emptyBeforeScan
            } else if viewModel.similarGroups.isEmpty {
                similarityDetectionBar
                    .coachmarkTarget(.similarControlsBar)
                Divider()
                allDoneState
            } else {
                VStack(spacing: 0) {
                    modeAndFilterBar
                    Divider()
                    similarityDetectionBar
                }
                .coachmarkTarget(.similarControlsBar)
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
        .alert(
            viewModel.t("Dọn nhanh tất cả nhóm ảnh tương tự", "Quick Clean All Similar Groups"),
            isPresented: $showQuickCleanConfirm
        ) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(
                viewModel.t("Giữ đề xuất & Xóa phần còn lại", "Keep Best & Remove Rest"),
                role: .destructive
            ) {
                Task { await viewModel.quickCleanAllGroups() }
            }
        } message: {
            let summary = viewModel.quickCleanAllSummary
            Text(
                viewModel.isFolderScope
                    ? viewModel.t(
                        "Tự động giữ lại \(summary.keepCount) ảnh đề xuất (mỗi nhóm 1 ảnh) và chuyển \(summary.deleteCount) tệp tương tự còn lại (ước tính \(Formatters.fileSize(summary.freedBytes))) vào Thùng rác macOS?",
                        "Keep \(summary.keepCount) recommended photos (1 per group) and move \(summary.deleteCount) similar files (est. \(Formatters.fileSize(summary.freedBytes))) to macOS Trash?"
                    )
                    : viewModel.t(
                        "Tự động giữ lại \(summary.keepCount) ảnh đề xuất (mỗi nhóm 1 ảnh) và chuyển \(summary.deleteCount) ảnh tương tự còn lại (ước tính \(Formatters.fileSize(summary.freedBytes))) vào \"Đã xóa gần đây\" trong Apple Photos?",
                        "Keep \(summary.keepCount) recommended photos (1 per group) and move \(summary.deleteCount) similar photos (est. \(Formatters.fileSize(summary.freedBytes))) to \"Recently Deleted\" in Apple Photos?"
                    )
            )
        }
        .alert(
            viewModel.t("Xác nhận xóa hàng loạt ảnh trùng", "Confirm Bulk Duplicate Delete"),
            isPresented: $showBulkDeleteConfirm
        ) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(
                viewModel.isFolderScope
                    ? viewModel.t(
                        "Chuyển \(viewModel.allGroupsSelectionSummary.deleteCount) tệp vào Thùng rác",
                        "Move \(viewModel.allGroupsSelectionSummary.deleteCount) files to Trash"
                    )
                    : viewModel.t(
                        "Chuyển \(viewModel.allGroupsSelectionSummary.deleteCount) ảnh vào Đã xóa gần đây",
                        "Move \(viewModel.allGroupsSelectionSummary.deleteCount) items to Recently Deleted"
                    ),
                role: .destructive
            ) {
                Task { await viewModel.deleteAllMarkedDuplicatesAcrossGroups() }
            }
        } message: {
            let summary = viewModel.allGroupsSelectionSummary
            Text(
                viewModel.isFolderScope
                    ? viewModel.t(
                        "Giữ an toàn \(summary.keptCount) ảnh đang chọn giữ và chuyển \(summary.deleteCount) tệp trùng đã đánh dấu (ước tính giải phóng ~\(Formatters.fileSize(summary.freedBytes))) vào Thùng rác macOS?",
                        "Safely keep \(summary.keptCount) selected photos and move \(summary.deleteCount) marked duplicates (est. ~\(Formatters.fileSize(summary.freedBytes))) to macOS Trash?"
                    )
                    : viewModel.t(
                        "Giữ an toàn \(summary.keptCount) ảnh đang chọn giữ và chuyển \(summary.deleteCount) ảnh trùng đã đánh dấu (ước tính giải phóng ~\(Formatters.fileSize(summary.freedBytes))) vào \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày.",
                        "Safely keep \(summary.keptCount) selected photos and move \(summary.deleteCount) marked duplicates (est. ~\(Formatters.fileSize(summary.freedBytes))) to \"Recently Deleted\" in Apple Photos? You can restore them within 30 days."
                    )
            )
        }
        .onChange(of: viewModel.similarityPreset) { _, _ in
            viewModel.handleScanOptionChanged()
        }
        .onChange(of: viewModel.includeCrossDayDuplicates) { _, _ in
            viewModel.handleScanOptionChanged()
        }
        .onAppear {
            installKeyMonitor()
            let warmIDs = Array(viewModel.filteredSimilarGroups.prefix(15).flatMap { $0.items.map(\.id) }.prefix(80))
            viewModel.prefetchThumbnails(assetIDs: warmIDs)
        }
        .onDisappear {
            removeKeyMonitor()
        }
    }

    // MARK: - Top Mode Switcher, Filter Pills, Auto-Mark Rule, Metadata Merge & Review Album

    private var modeAndFilterBar: some View {
        let markedCount = viewModel.allGroupsSelectionSummary.deleteCount

        return VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                Picker(viewModel.t("Chế độ xem", "View Mode"), selection: $viewModel.similarViewMode) {
                    ForEach(SimilarViewMode.allCases) { mode in
                        Text(mode.title(lang: viewModel.appLanguage)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)

                if viewModel.similarViewMode == .allGroups {
                    ForEach(SimilarGroupFilter.allCases) { filter in
                        QuietFilterChip(
                            title: filter.title(lang: viewModel.appLanguage),
                            count: viewModel.similarGroupCount(for: filter),
                            isSelected: viewModel.similarGroupFilter == filter
                        ) {
                            viewModel.similarGroupFilter = filter
                        }
                        .noWrap()
                    }

                    Button(viewModel.t("Giữ tất cả (Bỏ xóa)", "Keep All")) {
                        viewModel.keepAllAcrossAllGroups()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .noWrap()
                    .disabled(viewModel.isPerformingAction)

                    Button(viewModel.t("Tự chọn lại đề xuất", "Reset Auto-Mark")) {
                        viewModel.resetAllGroupsToRecommended()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .noWrap()
                    .disabled(viewModel.isPerformingAction)
                }

                Button(viewModel.t("Tiêu chí chọn ảnh?", "Scoring Criteria?")) {
                    showCriteriaPopover.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .popover(isPresented: $showCriteriaPopover, arrowEdge: .bottom) {
                    ScoringCriteriaPopover()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            FlowLayout(spacing: 10, lineSpacing: 6) {
                HStack(spacing: 6) {
                    Text(viewModel.t("Quy tắc giữ:", "Auto-mark:"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .noWrap()

                    Picker(viewModel.t("Quy tắc tự chọn ảnh giữ", "Auto-Mark Rule"), selection: $viewModel.autoMarkRule) {
                        ForEach(AutoMarkRule.allCases) { rule in
                            Text(L10n.autoMarkRuleName(rule, lang: viewModel.appLanguage)).tag(rule)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 205)
                    .disabled(viewModel.isPerformingAction)
                }

                Toggle(
                    viewModel.t("Gộp Yêu thích & Album", "Merge Favorites & Albums"),
                    isOn: $viewModel.mergeMetadataOnDelete
                )
                .toggleStyle(.checkbox)
                .font(.caption.weight(.medium))
                .foregroundStyle(DesignTokens.primaryText)
                .noWrap()
                .disabled(viewModel.isPerformingAction || viewModel.isFolderScope)
                .help(
                    viewModel.t(
                        "Trước khi xóa ảnh trùng, tự động chuyển trạng thái Yêu thích và toàn bộ Album của ảnh trùng sang ảnh giữ lại.",
                        "Before deleting duplicates, automatically transfer Favorites and Album memberships to the kept winner."
                    )
                )

                Button {
                    Task { await viewModel.sendMarkedDuplicatesToReviewAlbum() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.stack.badge.plus")
                            .font(.system(size: 11, weight: .medium))
                        Text(viewModel.t("Gom vào Album Xem lại", "Send to Review Album"))
                            .noWrap()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(markedCount == 0 || viewModel.isPerformingAction || viewModel.isFolderScope)
                .help(
                    viewModel.t(
                        "Thêm \(markedCount) ảnh trùng đang đánh dấu vào album \"\(AppViewModel.reviewAlbumTitle)\" trong Apple Photos mà không xóa.",
                        "Add \(markedCount) marked duplicates to \"\(AppViewModel.reviewAlbumTitle)\" in Apple Photos without deleting."
                    )
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Similarity Sensitivity & Cross-Day Detection Sub-Bar (Contextual to Similar Tab)

    private var similarityDetectionBar: some View {
        FlowLayout(spacing: 12, lineSpacing: 6) {
            HStack(spacing: 6) {
                Text(L10n.similarityLabel(viewModel.appLanguage))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .noWrap()

                Picker(L10n.similarityLabel(viewModel.appLanguage), selection: $viewModel.similarityPreset) {
                    ForEach(SimilarityPreset.allCases) { preset in
                        Text(preset.shortLabel(lang: viewModel.appLanguage)).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 190)
                .disabled(viewModel.isScanning || viewModel.isPerformingAction)
                .help(
                    viewModel.t(
                        "Chặt (0.22): trùng y hệt · Vừa (0.34): chụp liên tiếp · Rộng (0.46): cùng góc chụp",
                        "Tight (0.22): exact duplicates · Medium (0.34): burst shots · Wide (0.46): similar angles"
                    )
                )
            }

            Toggle(L10n.crossDayDuplicates(viewModel.appLanguage), isOn: $viewModel.includeCrossDayDuplicates)
                .toggleStyle(.checkbox)
                .font(.caption.weight(.medium))
                .foregroundStyle(DesignTokens.primaryText)
                .noWrap()
                .disabled(viewModel.isScanning || viewModel.isPerformingAction)
                .help(
                    viewModel.t(
                        "Tìm cả ảnh trùng lặp lưu lại từ Zalo, Messenger hoặc tải về ở những ngày khác nhau.",
                        "Also group duplicate images saved or downloaded across different days."
                    )
                )

            Text(
                viewModel.t(
                    "Đổi độ giống sẽ gom nhóm lại tức thì từ cache",
                    "Changing sensitivity re-groups instantly from cache"
                )
            )
            .font(.caption2)
            .foregroundStyle(DesignTokens.tertiaryText)
            .noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 7)
        .background(DesignTokens.cardSurface)
    }

    // MARK: - Multi-Group Mode ("Toàn bộ nhóm" — Virtualized Fixed-Height Horizontal Strips)

    private var multiGroupWorkspace: some View {
        let displayedGroups = viewModel.filteredSimilarGroups
        let indexByGroupID = viewModel.cachedSimilarGroupIndexByID

        return VStack(spacing: 0) {
            if displayedGroups.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Text("Không có nhóm nào khớp bộ lọc \"\(viewModel.similarGroupFilter.rawValue)\"")
                        .font(.headline)
                    Button("Xem tất cả \(viewModel.similarGroups.count) nhóm") {
                        viewModel.similarGroupFilter = .all
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DesignTokens.canvasBackground)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(displayedGroups) { group in
                            multiGroupRow(
                                group: group,
                                displayNumber: indexByGroupID[group.id] ?? 1
                            )
                            Divider()
                        }
                    }
                }
                .background(DesignTokens.canvasBackground)
            }

            Divider()
            multiGroupBottomBar
        }
    }

    @ViewBuilder
    private func multiGroupRow(group: SimilarGroup, displayNumber: Int) -> some View {
        let kept = viewModel.keptIDs(for: group)
        let deleteCount = max(0, group.items.count - kept.count)
        let allKeptPicked = viewModel.areAllKeptInCurated(for: group)
        let allKeptInGroup = kept.count >= group.items.count

        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                HStack(spacing: 6) {
                    Text("Nhóm #\(displayNumber)")
                        .font(.callout.weight(.semibold))
                        .tabularDigits()
                        .noWrap()

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Text(Formatters.dateTime(group.captureDate ?? group.items.first?.creationDate))
                        .font(.caption)
                        .tabularDigits()
                        .foregroundStyle(.secondary)
                        .noWrap()

                    Text("· \(group.items.count) ảnh")
                        .font(.caption)
                        .tabularDigits()
                        .foregroundStyle(.secondary)
                        .noWrap()

                    HStack(spacing: 4) {
                        Text("Giữ \(kept.count)")
                            .foregroundStyle(DesignTokens.keep)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("Xóa \(deleteCount)")
                            .foregroundStyle(deleteCount > 0 ? DesignTokens.destructive : .secondary)
                    }
                    .font(.caption.weight(.medium))
                    .tabularDigits()
                    .noWrap()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(DesignTokens.mutedTagBackground, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                }

                Button("Giữ cả nhóm") {
                    viewModel.keepAllInGroup(group)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(allKeptInGroup || viewModel.isPerformingAction)

                Button("Chỉ giữ đẹp nhất") {
                    viewModel.resetGroupToRecommended(group)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(viewModel.isPerformingAction)

                Button("Mở 1 nhóm") {
                    viewModel.openGroupInFocusMode(group)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()

                Button(allKeptPicked ? "Đã lưu chọn" : "Lưu ảnh giữ") {
                    Task { await viewModel.toggleCuratedForKept(in: group) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(kept.isEmpty || viewModel.isPerformingAction)

                Button("Chốt nhóm này") {
                    Task { await viewModel.commitGroup(group) }
                }
                .buttonStyle(.borderedProminent)
                .tint(deleteCount > 0 ? DesignTokens.keep : DesignTokens.accent)
                .controlSize(.small)
                .noWrap()
                .disabled(viewModel.isPerformingAction)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Fixed-height horizontal LazyHStack inside outer LazyVStack (zero nested grids!)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: DesignTokens.gridSpacing) {
                    ForEach(group.items) { item in
                        SimilarPhotoTileView(
                            item: item,
                            isKept: kept.contains(item.id),
                            isRecommended: item.id == group.recommendedKeepID,
                            inPicked: viewModel.isInCurated(item.id),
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
                            onTogglePicked: {
                                viewModel.toggleStoryPick(photoID: item.id)
                            },
                            onSearchSimilar: {
                                Task { await viewModel.searchSimilar(toAssetID: item.id) }
                            },
                            onSendToCompression: {
                                viewModel.sendToCompression(assetIDs: [item.id])
                            }
                        )
                        .equatable()
                    }
                }
            }
            .frame(height: 222)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 12)
    }

    // MARK: - Sticky Bottom Bulk Action Bar ("Toàn bộ nhóm")

    private var multiGroupBottomBar: some View {
        let summary = viewModel.allGroupsSelectionSummary

        return FlowLayout(spacing: 10, lineSpacing: 6) {
            HStack(spacing: 8) {
                Text("Đang giữ: \(summary.keptCount) ảnh")
                    .font(.callout.weight(.medium))
                    .tabularDigits()
                    .foregroundStyle(DesignTokens.keep)
                    .noWrap()

                Text("·")
                    .foregroundStyle(.tertiary)

                Text("Đánh dấu xóa: \(summary.deleteCount) ảnh")
                    .font(.callout.weight(.medium))
                    .tabularDigits()
                    .foregroundStyle(summary.deleteCount > 0 ? DesignTokens.destructive : .secondary)
                    .noWrap()

                if summary.freedBytes > 0 {
                    Text("(ước tính giảm ~\(Formatters.fileSize(summary.freedBytes)))")
                        .font(.callout)
                        .tabularDigits()
                        .foregroundStyle(.secondary)
                        .noWrap()
                }
            }

            Button("Thêm tất cả ảnh giữ vào Chọn ảnh") {
                Task { await viewModel.addAllKeptPhotosToCurated() }
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(summary.keptCount == 0 || viewModel.isPerformingAction)

            Button("Xóa tất cả \(summary.deleteCount) ảnh trùng đã đánh dấu") {
                showBulkDeleteConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.destructive)
            .controlSize(.regular)
            .noWrap()
            .disabled(summary.deleteCount == 0 || viewModel.isPerformingAction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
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
                    .controlSize(.small)
                    .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)
                    .help("Nhóm trước")

                    Text("Nhóm \(viewModel.currentGroupIndex + 1) / \(viewModel.similarGroups.count)")
                        .font(.callout.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(DesignTokens.mutedTagBackground, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))

                    Button {
                        viewModel.nextGroup()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)
                    .help("Nhóm sau")
                }

                Divider()
                    .frame(height: 16)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(Formatters.dateTime(group.captureDate ?? group.items.first?.creationDate))
                            .font(.callout.weight(.medium))
                            .tabularDigits()
                        Text("· \(group.items.count) ảnh tương tự")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Text("Giữ \(kept.count)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DesignTokens.keep)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("Sẽ xóa \(deleteCount)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(deleteCount > 0 ? DesignTokens.destructive : .secondary)
                        if viewModel.resolvedGroupsCount > 0 {
                            Text("· Đã xử lý \(viewModel.resolvedGroupsCount)/\(totalDenominator) nhóm")
                                .font(.caption)
                                .tabularDigits()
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

                Button("Dọn nhanh tất cả nhóm") {
                    showQuickCleanConfirm = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.similarGroups.isEmpty || viewModel.isPerformingAction)
            }

            HStack(spacing: 14) {
                ProgressView(value: progressFraction)
                    .progressViewStyle(.linear)
                    .tint(DesignTokens.keep)
                    .frame(maxWidth: 220)

                HStack(spacing: 10) {
                    shortcutHint(key: "1–9", label: "Giữ/Xóa")
                    shortcutHint(key: "Enter", label: "Chốt nhóm")
                    shortcutHint(key: "H", label: "Lưu chọn")
                    shortcutHint(key: "←/→", label: "Bỏ qua")
                    shortcutHint(key: "Space", label: "Xem lớn")
                }

                Spacer()
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 9)
        .background(DesignTokens.panelBackground)
    }

    private func shortcutHint(key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.caption2.weight(.semibold).monospaced())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(DesignTokens.mutedTagBackground, in: RoundedRectangle(cornerRadius: 4))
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
                HStack(spacing: 12) {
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
                    HStack(spacing: 12) {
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
        .background(DesignTokens.canvasBackground)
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
        let inPicked = viewModel.isInCurated(item.id)
        let isHighlighted = viewModel.highlightedPhotoIndex == index
        let tags = Array((item.scoreBreakdown?.summaryTags ?? []).prefix(3))
        let scorePercent = Int((min(max(item.qualityScore, 0), 1) * 100).rounded())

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
                    DesignTokens.destructive.opacity(0.10)
                        .allowsHitTesting(false)
                }

                VStack {
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(index + 1)")
                            .font(.caption.bold())
                            .tabularDigits()
                            .frame(width: 24, height: 24)
                            .background(
                                isKept ? DesignTokens.keep : Color.black.opacity(0.75),
                                in: Circle()
                            )
                            .foregroundStyle(.white)

                        Text(isKept ? "Giữ" : "Sẽ xóa")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                isKept ? DesignTokens.keep : DesignTokens.destructive,
                                in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius)
                            )
                            .foregroundStyle(.white)

                        Spacer()

                        HStack(spacing: 5) {
                            Text("\(scorePercent)đ")
                                .font(.caption2.weight(.semibold))
                                .tabularDigits()
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)

                            ScoreInfoButton(photo: item, isRecommended: isRecommended)
                        }
                    }
                    .padding(10)

                    Spacer()

                    HStack(alignment: .bottom, spacing: 8) {
                        if isRecommended {
                            Text("Đề xuất")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(DesignTokens.warning, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)
                        }

                        Spacer()

                        Button {
                            viewModel.toggleStoryPick(photoID: item.id)
                        } label: {
                            Image(systemName: inPicked ? "heart.fill" : "heart")
                                .font(.caption.weight(.semibold))
                                .padding(7)
                                .background(
                                    inPicked ? DesignTokens.favorite : Color.black.opacity(0.68),
                                    in: Circle()
                                )
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .help(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video")

                        Button {
                            viewModel.highlightedPhotoIndex = index
                            viewModel.previewComparisonGroup = group
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.caption.weight(.semibold))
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
                    HStack(spacing: 4) {
                        ForEach(tags, id: \.self) { tag in
                            QuietTagPill(tag)
                        }
                        Spacer(minLength: 0)
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("\(item.pixelWidth) × \(item.pixelHeight)")
                                .font(.caption.weight(.medium))
                                .tabularDigits()
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(Formatters.fileSize(item.estimatedFileSize))
                                .font(.caption)
                                .tabularDigits()
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Text(Formatters.timeOnly(item.creationDate))
                                .font(.caption2)
                                .tabularDigits()
                                .foregroundStyle(.secondary)
                            if item.hasFaces {
                                Text("Khuôn mặt")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if item.isFavorite {
                                Text("Yêu thích")
                                    .font(.caption2)
                                    .foregroundStyle(DesignTokens.warning)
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
            .padding(.vertical, 8)
            .background(DesignTokens.cardSurface)
            .contentShape(Rectangle())
            .onTapGesture {
                let shiftPressed = NSEvent.modifierFlags.contains(.shift)
                viewModel.handleSimilarTileClick(photoID: item.id, in: group, shiftPressed: shiftPressed)
            }
        }
        .frame(height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(
                    isKept ? DesignTokens.keep : DesignTokens.destructive.opacity(0.65),
                    lineWidth: isKept ? 2.5 : 1.5
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius + 2)
                .stroke(
                    isHighlighted ? DesignTokens.accent.opacity(0.65) : Color.clear,
                    lineWidth: 1.5
                )
                .padding(-3)
        )
        .contextMenu {
            Button("Xem lớn") { viewModel.previewPhoto = item }
            if !item.isVideo {
                Button("Tìm ảnh tương tự") {
                    Task { await viewModel.searchSimilar(toAssetID: item.id) }
                }
            }
            Button(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video") {
                viewModel.toggleStoryPick(photoID: item.id)
            }
            Button("Đưa sang Nén & Tiết kiệm") {
                viewModel.sendToCompression(assetIDs: [item.id])
            }
        }
    }

    // MARK: - Focus Mode Bottom Action Bar

    @ViewBuilder
    private func focusBottomActionBar(_ group: SimilarGroup) -> some View {
        let kept = viewModel.keptIDs(for: group)
        let deleteCount = max(0, group.items.count - kept.count)
        let allKeptPicked = viewModel.areAllKeptInCurated(for: group)

        FlowLayout(spacing: 10, lineSpacing: 6) {
            Button("Nhóm trước (←)") {
                viewModel.previousGroup()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)

            Button("Bỏ qua (→)") {
                viewModel.nextGroup()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.similarGroups.count <= 1 || viewModel.isPerformingAction)

            Button("Xem lớn (Space)") {
                viewModel.openQuickLookForHighlightedPhoto()
            }
            .buttonStyle(.bordered)
            .noWrap()

            Button(allKeptPicked ? "Đã lưu chọn (H)" : "Lưu ảnh giữ (H)") {
                Task { await viewModel.toggleCuratedForCurrentGroupKept() }
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(kept.isEmpty || viewModel.isPerformingAction)

            Button {
                Task { await viewModel.commitCurrentGroup() }
            } label: {
                let title: String = {
                    if deleteCount == 0 {
                        return "Chốt nhóm · Giữ tất cả (Enter)"
                    } else if kept.isEmpty {
                        return "Chốt nhóm · Xóa \(deleteCount) ảnh (Enter)"
                    } else {
                        return "Chốt nhóm · Giữ \(kept.count), Xóa \(deleteCount) (Enter)"
                    }
                }()
                Text(title)
                    .font(.callout.weight(.semibold))
                    .noWrap()
            }
            .buttonStyle(.borderedProminent)
            .tint(deleteCount > 0 ? DesignTokens.keep : DesignTokens.accent)
            .controlSize(.regular)
            .noWrap()
            .disabled(viewModel.isPerformingAction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Empty & Done States

    private var emptyBeforeScan: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Chọn ảnh tương tự nhanh")
                .font(.title3.weight(.semibold))
            Text("Quét thư viện để tự động gom nhóm ảnh chụp liên tiếp hoặc giống nhau, phân tích độ nét khuôn mặt & độ mở mắt, rồi chọn hàng loạt hoặc duyệt từng nhóm bằng bàn phím.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)
            Button("Quét") {
                viewModel.startScan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvasBackground)
    }

    private var allDoneState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(viewModel.resolvedGroupsCount > 0 ? "Đã hoàn tất tất cả nhóm ảnh tương tự" : "Không tìm thấy nhóm ảnh tương tự")
                .font(.title3.weight(.semibold))

            if viewModel.deletedCountThisSession > 0 {
                Text("Phiên này đã dọn \(viewModel.deletedCountThisSession) ảnh · Tiết kiệm ~\(Formatters.fileSize(viewModel.freedBytesThisSession)).")
                    .font(.callout)
                    .tabularDigits()
                    .foregroundStyle(.secondary)
            } else {
                Text("Bạn có thể chỉnh độ giống sang Rộng hoặc bật Gom trùng khác ngày rồi quét lại.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button("Mở Chọn ảnh & Video (\(viewModel.storyPickedPhotos.count))") {
                    viewModel.selectedTab = .storyPicker
                }
                .buttonStyle(.borderedProminent)

                Button("Quét lại") {
                    viewModel.startScan()
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Keyboard Shortcut Monitor (Focus mode: 1-9, Enter, H, ←/→, Space)

    private func installKeyMonitor() {
        keyMonitor.start { event in
            handleKeyEvent(event)
        }
    }

    private func removeKeyMonitor() {
        keyMonitor.stop()
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard !viewModel.isWalkthroughActive else { return false }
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

// MARK: - Isolated Equatable Tile for Virtualized Multi-Group Strip (Quiet, No shadow, No animation, 240x240)

private struct SimilarPhotoTileView: View, Equatable {
    let item: PhotoItem
    let isKept: Bool
    let isRecommended: Bool
    let inPicked: Bool
    let viewModel: AppViewModel
    let onTap: (Bool) -> Void
    let onDoubleTap: () -> Void
    let onTogglePicked: () -> Void
    let onSearchSimilar: () -> Void
    let onSendToCompression: () -> Void

    nonisolated static func == (lhs: SimilarPhotoTileView, rhs: SimilarPhotoTileView) -> Bool {
        lhs.item == rhs.item
            && lhs.isKept == rhs.isKept
            && lhs.isRecommended == rhs.isRecommended
            && lhs.inPicked == rhs.inPicked
    }

    var body: some View {
        let scorePercent = Int((min(max(item.qualityScore, 0), 1) * 100).rounded())
        let tags = Array((item.scoreBreakdown?.summaryTags ?? []).prefix(2))

        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.black.opacity(0.9)

                PhotoThumbnailView(
                    assetID: item.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(width: 185, height: 155)
                .clipped()
                .opacity(isKept ? 1.0 : 0.42)

                if !isKept {
                    DesignTokens.destructive.opacity(0.10)
                        .allowsHitTesting(false)
                }

                VStack {
                    HStack(alignment: .top, spacing: 4) {
                        Text(isKept ? "Giữ" : "Sẽ xóa")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                isKept ? DesignTokens.keep : DesignTokens.destructive,
                                in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius)
                            )
                            .foregroundStyle(.white)

                        Spacer()

                        HStack(spacing: 3) {
                            Text("\(scorePercent)đ")
                                .font(.caption2.weight(.semibold))
                                .tabularDigits()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)

                            ScoreInfoButton(photo: item, isRecommended: isRecommended)
                        }
                    }
                    .padding(6)

                    Spacer()

                    HStack(alignment: .bottom, spacing: 4) {
                        if isRecommended {
                            Text("Đề xuất")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(DesignTokens.warning, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)
                        }

                        Spacer()

                        Button(action: onTogglePicked) {
                            Image(systemName: inPicked ? "heart.fill" : "heart")
                                .font(.caption2.weight(.semibold))
                                .padding(5)
                                .background(
                                    inPicked ? DesignTokens.favorite : Color.black.opacity(0.62),
                                    in: Circle()
                                )
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .help(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video")
                    }
                    .padding(6)
                }
            }
            .frame(width: 185, height: 155)
            .contentShape(Rectangle())
            .instantClick(
                onSingleClick: {
                    onTap(NSEvent.modifierFlags.contains(.shift))
                },
                onDoubleClick: onDoubleTap
            )

            VStack(alignment: .leading, spacing: 3) {
                if !tags.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(tags, id: \.self) { tag in
                            QuietTagPill(tag)
                        }
                    }
                } else if item.scoreBreakdown?.hasClosedEyes == true {
                    QuietTagPill("Nhắm mắt")
                }

                HStack {
                    Text(Formatters.fileSize(item.estimatedFileSize))
                        .font(.caption2.weight(.medium))
                        .tabularDigits()
                    Spacer()
                    if item.pixelWidth > 0 && item.pixelHeight > 0 {
                        Text("\(item.pixelWidth)×\(item.pixelHeight)")
                            .font(.caption2)
                            .tabularDigits()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(width: 185, height: 61, alignment: .topLeading)
            .background(DesignTokens.cardSurface)
            .contentShape(Rectangle())
            .instantClick(
                onSingleClick: {
                    onTap(NSEvent.modifierFlags.contains(.shift))
                },
                onDoubleClick: onDoubleTap
            )
        }
        .frame(width: 185, height: 216)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(
                    isKept ? DesignTokens.keep : DesignTokens.destructive.opacity(0.65),
                    lineWidth: isKept ? 2.5 : 1.5
                )
        )
        .contextMenu {
            Button("Xem lớn", action: onDoubleTap)
            if !item.isVideo {
                Button("Tìm ảnh tương tự", action: onSearchSimilar)
            }
            Button(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video", action: onTogglePicked)
            Button("Đưa sang Nén & Tiết kiệm", action: onSendToCompression)
        }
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
            Image(systemName: "info.circle")
                .font(.caption2.weight(.semibold))
                .padding(4)
                .background(.black.opacity(0.68), in: Circle())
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
                        Text("Được đề xuất là ảnh đẹp nhất nhóm")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.warning)
                    }
                }
                Spacer()
                Text("\(totalScore)đ")
                    .font(.title2.bold())
                    .tabularDigits()
                    .foregroundStyle(totalScore >= 70 ? DesignTokens.keep : (totalScore >= 45 ? DesignTokens.warning : DesignTokens.destructive))
            }

            Divider()

            if let b = breakdown {
                VStack(alignment: .leading, spacing: 8) {
                    metricRow(label: "Thẩm mỹ AI", value: b.aestheticNorm, tint: DesignTokens.accent)

                    if let faceQ = b.faceQualityNorm {
                        metricRow(
                            label: "Chất lượng khuôn mặt (\(max(1, b.faceCount)) mặt)",
                            value: faceQ,
                            tint: DesignTokens.accent
                        )
                    }

                    if let faceSharp = b.faceSharpnessNorm {
                        metricRow(label: "Độ nét vùng mặt", value: faceSharp, tint: DesignTokens.accent)
                    }

                    if let eyes = b.eyesOpenScore {
                        metricRow(
                            label: b.hasClosedEyes ? "Độ mở mắt (Nhắm mắt)" : "Độ mở mắt",
                            value: eyes,
                            tint: b.hasClosedEyes ? DesignTokens.destructive : DesignTokens.keep
                        )
                    }

                    metricRow(label: "Độ nét tổng thể", value: b.sharpnessNorm, tint: .secondary)
                    metricRow(
                        label: "Độ phân giải (\(photo.pixelWidth)×\(photo.pixelHeight))",
                        value: b.resolutionNorm,
                        tint: .secondary
                    )
                }

                if b.exposurePenalty > 0.01 {
                    Text("Trừ điểm phơi sáng: -\(Int((b.exposurePenalty * 100).rounded()))đ")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.warning)
                }

                if !b.summaryTags.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Lý do đánh giá:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            ForEach(b.summaryTags, id: \.self) { tag in
                                QuietTagPill(tag)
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
                Text("Đã đánh dấu Yêu thích trong Apple Photos (ưu tiên khi hòa điểm).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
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
                    .font(.caption.weight(.semibold))
                    .tabularDigits()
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
            Text("Tiêu chí chọn ảnh đẹp nhất (Apple Vision)")
                .font(.headline)

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                Text("1. Ảnh chân dung / có khuôn mặt")
                    .font(.callout.weight(.semibold))
                Text("• Thẩm mỹ AI: 30% · Chất lượng khuôn mặt: 25%\n• Độ nét riêng vùng mặt: 20% · Độ mở mắt (EAR): 15%\n• Độ phân giải: 10%\n• Trừ nặng -25đ nếu nhắm mắt hoặc phơi sáng quá tối/cháy sáng; luôn ưu tiên ảnh mở mắt khi điểm gần nhau.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("2. Ảnh phong cảnh / không có mặt")
                    .font(.callout.weight(.semibold))
                Text("• Thẩm mỹ AI: 50% · Độ nét tổng thể: 35% · Độ phân giải: 15%\n• Trừ điểm nếu ảnh quá tối, cháy sáng hoặc rung mờ.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("3. Tối ưu 2 tầng + Cache SQLite siêu nhẹ")
                    .font(.callout.weight(.semibold))
                Text("• Tầng 1 quét nhanh ở 299px để gom nhóm & phân loại chủ đề/người.\n• Tầng 2 chỉ soi kỹ khuôn mặt & độ mở mắt (512px) cho ảnh nằm trong nhóm trùng lặp.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 390)
    }
}
