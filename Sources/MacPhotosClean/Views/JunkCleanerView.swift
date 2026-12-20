import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct JunkCleanerView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showDeleteConfirm = false
    @State private var showEmptyAlbumsConfirm = false
    @State private var keyMonitor = LocalKeyMonitor()

    private let columns = [
        GridItem(.adaptive(minimum: 175, maximum: 210), spacing: DesignTokens.gridSpacing)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !viewModel.emptyAlbums.isEmpty {
                emptyAlbumsBanner
                Divider()
            }

            filterAndActionBar
                .coachmarkTarget(.junkNonPeopleBar)
            Divider()

            if !viewModel.hasScannedOnce && !viewModel.isScanning {
                emptyBeforeScan
            } else if viewModel.junkItems.isEmpty && !viewModel.isScanning {
                emptyCleanState
            } else if viewModel.filteredJunkItems.isEmpty {
                emptyFilteredState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: DesignTokens.gridSpacing) {
                        ForEach(viewModel.filteredJunkItems) { item in
                            JunkTileView(
                                item: item,
                                isSelected: viewModel.selectedJunkIDs.contains(item.id),
                                isFocused: viewModel.focusedJunkID == item.id,
                                viewModel: viewModel,
                                onToggle: { shiftPressed in
                                    viewModel.handleJunkTileClick(itemID: item.id, shiftPressed: shiftPressed)
                                },
                                onPreview: {
                                    viewModel.focusedJunkID = item.id
                                    viewModel.previewPhoto = item.photo
                                },
                                onSearchSimilar: {
                                    Task { await viewModel.searchSimilar(toAssetID: item.photo.id) }
                                },
                                onTogglePicked: {
                                    viewModel.toggleStoryPick(photoID: item.photo.id)
                                }
                            )
                            .equatable()
                        }
                    }
                    .padding(14)
                }
                .background(DesignTokens.canvasBackground)
            }
        }
        .alert(
            viewModel.isFolderScope
                ? viewModel.t("Xác nhận chuyển vào Thùng rác macOS", "Confirm Move to macOS Trash")
                : viewModel.t("Xác nhận chuyển vào Đã xóa gần đây", "Confirm Move to Recently Deleted"),
            isPresented: $showDeleteConfirm
        ) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(
                viewModel.t(
                    "Chuyển \(viewModel.selectedJunkIDs.count) ảnh",
                    "Move \(viewModel.selectedJunkIDs.count) items"
                ),
                role: .destructive
            ) {
                Task { await viewModel.deleteSelectedJunk() }
            }
        } message: {
            Text(
                viewModel.isFolderScope
                    ? viewModel.t(
                        "Chuyển \(viewModel.selectedJunkIDs.count) tệp đã chọn (ước tính \(Formatters.fileSize(viewModel.selectedJunkBytes))) vào Thùng rác macOS? Bạn có thể khôi phục từ Thùng rác.",
                        "Move \(viewModel.selectedJunkIDs.count) selected files (est. \(Formatters.fileSize(viewModel.selectedJunkBytes))) to macOS Trash? You can restore them from Trash."
                    )
                    : viewModel.t(
                        "Chuyển \(viewModel.selectedJunkIDs.count) mục đã chọn (ước tính \(Formatters.fileSize(viewModel.selectedJunkBytes))) vào thư mục \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày.",
                        "Move \(viewModel.selectedJunkIDs.count) selected items (est. \(Formatters.fileSize(viewModel.selectedJunkBytes))) to \"Recently Deleted\" in Apple Photos? You can restore them within 30 days."
                    )
            )
        }
        .alert(viewModel.t("Dọn sạch album rỗng?", "Delete Empty Albums?"), isPresented: $showEmptyAlbumsConfirm) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(
                viewModel.t(
                    "Xóa \(viewModel.emptyAlbums.count) album rỗng",
                    "Delete \(viewModel.emptyAlbums.count) empty albums"
                ),
                role: .destructive
            ) {
                Task { await viewModel.deleteAllEmptyAlbums() }
            }
        } message: {
            let names = viewModel.emptyAlbums.prefix(5).map(\.title).joined(separator: ", ")
            let suffix = viewModel.emptyAlbums.count > 5
                ? viewModel.t(" và \(viewModel.emptyAlbums.count - 5) album khác", " and \(viewModel.emptyAlbums.count - 5) more")
                : ""
            Text(
                viewModel.t(
                    "Xóa \(viewModel.emptyAlbums.count) album trống (0 ảnh): \(names)\(suffix). Thao tác này chỉ xóa vỏ album rỗng — hoàn toàn không xóa bất kỳ ảnh hay video nào trong Apple Photos.",
                    "Delete \(viewModel.emptyAlbums.count) empty albums (0 photos): \(names)\(suffix). Only empty album containers are removed — no photos or videos are deleted."
                )
            )
        }
        .onAppear {
            installKeyMonitor()
            let ids = Array(viewModel.filteredJunkItems.prefix(60).map(\.id))
            viewModel.prefetchThumbnails(assetIDs: ids)
        }
        .onDisappear {
            removeKeyMonitor()
        }
    }

    // MARK: - Empty Albums Cleanup Banner

    private var emptyAlbumsBanner: some View {
        let previewNames = viewModel.emptyAlbums.prefix(3).map { "\($0.title) (0)" }.joined(separator: ", ")
        let moreText = viewModel.emptyAlbums.count > 3 ? ", ..." : ""

        return HStack(spacing: 10) {
            Text("Phát hiện \(viewModel.emptyAlbums.count) album rỗng (0 ảnh): \(previewNames)\(moreText)")
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Button("Dọn album rỗng") {
                showEmptyAlbumsConfirm = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.isPerformingAction)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 8)
        .background(DesignTokens.warning.opacity(0.08))
    }

    // MARK: - Filter Chips & Action Toolbar

    private var filterAndActionBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                ForEach(JunkFilter.allOptions) { filter in
                    QuietFilterChip(
                        title: filter.title(lang: viewModel.appLanguage),
                        count: viewModel.junkCount(for: filter),
                        isSelected: viewModel.junkFilter == filter
                    ) {
                        viewModel.junkFilter = filter
                        if let first = viewModel.filteredJunkItems.first,
                           viewModel.focusedJunkID == nil || !viewModel.filteredJunkItems.contains(where: { $0.id == viewModel.focusedJunkID }) {
                            viewModel.focusedJunkID = first.id
                        }
                    }
                    .noWrap()
                }

                Picker(viewModel.t("Lọc theo người", "People Filter"), selection: $viewModel.junkPeopleFilter) {
                    ForEach(JunkPeopleFilter.allCases) { option in
                        Text(option.title(lang: viewModel.appLanguage)).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 270)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            FlowLayout(spacing: 8, lineSpacing: 6) {
                Button("Chọn tất cả không phải người (\(viewModel.nonPeopleJunkCount))") {
                    viewModel.selectAllNonPeopleJunk()
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accent)
                .controlSize(.small)
                .noWrap()
                .disabled(viewModel.nonPeopleJunkCount == 0 || viewModel.isPerformingAction)

                Button("Chọn tất cả") {
                    viewModel.selectAllFilteredJunk()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(viewModel.filteredJunkItems.isEmpty || viewModel.isPerformingAction)

                Button("Bỏ chọn") {
                    viewModel.deselectAllJunk()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(viewModel.selectedJunkIDs.isEmpty || viewModel.isPerformingAction)

                if viewModel.selectedJunkIDs.isEmpty {
                    Text("Hiển thị \(viewModel.filteredJunkItems.count) mục")
                        .font(.callout)
                        .tabularDigits()
                        .foregroundStyle(.secondary)
                        .noWrap()
                } else {
                    HStack(spacing: 6) {
                        Text("Đã chọn \(viewModel.selectedJunkIDs.count) mục")
                            .font(.callout.weight(.medium))
                            .tabularDigits()
                            .noWrap()
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text("Tiết kiệm ~\(Formatters.fileSize(viewModel.selectedJunkBytes))")
                            .font(.callout.weight(.medium))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.keep)
                            .noWrap()
                    }
                }

                Button(
                    viewModel.isFolderScope
                        ? viewModel.t(
                            "Chuyển \(viewModel.selectedJunkIDs.count) tệp vào Thùng rác macOS",
                            "Move \(viewModel.selectedJunkIDs.count) files to macOS Trash"
                        )
                        : viewModel.t(
                            "Chuyển \(viewModel.selectedJunkIDs.count) ảnh vào Đã xóa gần đây",
                            "Move \(viewModel.selectedJunkIDs.count) items to Recently Deleted"
                        )
                ) {
                    showDeleteConfirm = true
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.destructive)
                .controlSize(.regular)
                .noWrap()
                .disabled(viewModel.selectedJunkIDs.isEmpty || viewModel.isPerformingAction)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Empty States

    private var emptyBeforeScan: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Sẵn sàng dọn ảnh rác")
                .font(.title3.weight(.semibold))
            Text("Chọn phạm vi thời gian hoặc album ở thanh trên rồi bấm Quét để phát hiện ảnh chụp màn hình, ảnh mờ và video nặng.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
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

    private var emptyCleanState: some View {
        VStack(spacing: 10) {
            Spacer()
            Text("Thư viện sạch sẽ")
                .font(.title3.weight(.semibold))
            Text("Không phát hiện ảnh rác nào trong phạm vi đã quét.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if !viewModel.similarGroups.isEmpty {
                Button("Mở Ảnh tương tự (\(viewModel.similarGroups.count) nhóm)") {
                    viewModel.selectedTab = .similar
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvasBackground)
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 10) {
            Spacer()
            Text("Không có mục nào trong bộ lọc \"\(viewModel.junkFilter.title)\"")
                .font(.headline)
            Button("Xem tất cả (\(viewModel.junkItems.count))") {
                viewModel.junkFilter = .all
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Space Lightbox Keyboard Monitor

    private func installKeyMonitor() {
        keyMonitor.start { event in
            handleKeyEvent(event)
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard !viewModel.isWalkthroughActive else { return false }
        guard viewModel.selectedTab == .junk else { return false }
        guard event.window?.isKeyWindow == true, NSApp.modalWindow == nil else { return false }
        guard !(event.window?.firstResponder is NSTextView) else { return false }
        guard !showDeleteConfirm, !showEmptyAlbumsConfirm, viewModel.errorAlertMessage == nil else { return false }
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

        if event.keyCode == 49 {
            if let focusedID = viewModel.focusedJunkID,
               let found = viewModel.filteredJunkItems.first(where: { $0.id == focusedID }) {
                viewModel.previewPhoto = found.photo
                return true
            } else if let first = viewModel.filteredJunkItems.first {
                viewModel.focusedJunkID = first.id
                viewModel.previewPhoto = first.photo
                return true
            }
        }
        return false
    }

    private func removeKeyMonitor() {
        keyMonitor.stop()
    }
}

// MARK: - Isolated Equatable Junk Tile (Quiet, No shadows, 240x240 thumbs)

private struct JunkTileView: View, Equatable {
    let item: JunkItem
    let isSelected: Bool
    let isFocused: Bool
    let viewModel: AppViewModel
    let onToggle: (Bool) -> Void
    let onPreview: () -> Void
    let onSearchSimilar: () -> Void
    let onTogglePicked: () -> Void

    nonisolated static func == (lhs: JunkTileView, rhs: JunkTileView) -> Bool {
        lhs.item == rhs.item
            && lhs.isSelected == rhs.isSelected
            && lhs.isFocused == rhs.isFocused
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: item.photo.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 162)
                .frame(maxWidth: .infinity)
                .clipped()

                HStack(alignment: .top) {
                    Text(isSelected ? "Xóa" : "Chọn")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? DesignTokens.destructive : Color.black.opacity(0.55),
                            in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius)
                        )
                        .foregroundStyle(.white)

                    Spacer()

                    Text(shortCategoryLabel(for: item.category))
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)
                }
                .padding(7)

                VStack {
                    Spacer()
                    HStack {
                        if item.photo.isVideo {
                            Text(Formatters.duration(item.photo.duration))
                                .font(.caption2.weight(.semibold))
                                .tabularDigits()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Button(action: onPreview) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption2.weight(.semibold))
                                .padding(5)
                                .background(.black.opacity(0.62), in: Circle())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .help("Xem ảnh lớn (Space)")
                    }
                    .padding(7)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(Formatters.fileSize(item.photo.estimatedFileSize))
                        .font(.caption.weight(.medium))
                        .tabularDigits()
                    Spacer()
                    Text(Formatters.dateOnly(item.photo.creationDate))
                        .font(.caption2)
                        .tabularDigits()
                        .foregroundStyle(.secondary)
                }
                Text(item.reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(item.reason)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(DesignTokens.cardSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(
                    isSelected ? DesignTokens.destructive : (isFocused ? DesignTokens.accent.opacity(0.7) : DesignTokens.hairline),
                    lineWidth: isSelected ? 2 : (isFocused ? 1.5 : 1)
                )
        )
        .contentShape(Rectangle())
        .instantClick(
            onSingleClick: {
                onToggle(NSEvent.modifierFlags.contains(.shift))
            },
            onDoubleClick: onPreview
        )
        .contextMenu {
            Button("Xem lớn", action: onPreview)
            if !item.photo.isVideo {
                Button("Tìm ảnh tương tự", action: onSearchSimilar)
            }
            Button("Thêm / Bỏ khỏi Chọn ảnh & Video", action: onTogglePicked)
        }
    }

    private func shortCategoryLabel(for category: JunkCategory) -> String {
        switch category {
        case .screenshot: return "Chụp màn hình"
        case .blurryOrLowQuality: return "Mờ / Thấp"
        case .largeVideo: return "Video nặng"
        }
    }
}
