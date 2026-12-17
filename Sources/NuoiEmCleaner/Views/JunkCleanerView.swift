import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

public struct JunkCleanerView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showDeleteConfirm = false
    @State private var showEmptyAlbumsConfirm = false
    @State private var keyMonitor: Any?

    private let columns = [
        GridItem(.adaptive(minimum: 175, maximum: 210), spacing: 12)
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
            Divider()

            if !viewModel.hasScannedOnce && !viewModel.isScanning {
                emptyBeforeScan
            } else if viewModel.junkItems.isEmpty && !viewModel.isScanning {
                emptyCleanState
            } else if viewModel.filteredJunkItems.isEmpty {
                emptyFilteredState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(viewModel.filteredJunkItems) { item in
                            JunkTileView(
                                item: item,
                                isSelected: viewModel.selectedJunkIDs.contains(item.id),
                                isFocused: viewModel.focusedJunkID == item.id,
                                viewModel: viewModel,
                                onToggle: {
                                    viewModel.toggleJunkSelection(item.id)
                                },
                                onPreview: {
                                    viewModel.focusedJunkID = item.id
                                    viewModel.previewPhoto = item.photo
                                },
                                onSearchSimilar: {
                                    Task { await viewModel.searchSimilar(toAssetID: item.photo.id) }
                                },
                                onToggleCurated: {
                                    Task { await viewModel.toggleCurated(photoID: item.photo.id) }
                                }
                            )
                        }
                    }
                    .padding(14)
                }
            }
        }
        .alert("Xác nhận chuyển vào Đã xóa gần đây", isPresented: $showDeleteConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Chuyển \(viewModel.selectedJunkIDs.count) ảnh", role: .destructive) {
                Task { await viewModel.deleteSelectedJunk() }
            }
        } message: {
            Text(
                "Chuyển \(viewModel.selectedJunkIDs.count) mục đã chọn (ước tính \(Formatters.fileSize(viewModel.selectedJunkBytes))) vào thư mục \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày."
            )
        }
        .alert("Dọn sạch album rỗng?", isPresented: $showEmptyAlbumsConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa \(viewModel.emptyAlbums.count) album rỗng", role: .destructive) {
                Task { await viewModel.deleteAllEmptyAlbums() }
            }
        } message: {
            let names = viewModel.emptyAlbums.prefix(5).map(\.title).joined(separator: ", ")
            let suffix = viewModel.emptyAlbums.count > 5 ? " và \(viewModel.emptyAlbums.count - 5) album khác" : ""
            Text(
                "Xóa \(viewModel.emptyAlbums.count) album trống (0 ảnh): \(names)\(suffix). Thao tác này chỉ xóa vỏ album rỗng — hoàn toàn không xóa bất kỳ ảnh hay video nào trong Apple Photos."
            )
        }
        .onAppear {
            installKeyMonitor()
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
            Image(systemName: "folder.badge.questionmark")
                .foregroundStyle(.orange)
            Text("Phát hiện \(viewModel.emptyAlbums.count) album rỗng (0 ảnh) như \(previewNames)\(moreText)")
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Button {
                showEmptyAlbumsConfirm = true
            } label: {
                Label("Dọn sạch album rỗng", systemImage: "folder.badge.minus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
            .disabled(viewModel.isPerformingAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.09))
    }

    // MARK: - Filter Chips & Action Toolbar

    private var filterAndActionBar: some View {
        VStack(spacing: 10) {
            // Filter chips row
            HStack(spacing: 8) {
                ForEach(JunkFilter.allOptions) { filter in
                    let isSelected = viewModel.junkFilter == filter
                    let count = viewModel.junkCount(for: filter)

                    Button {
                        viewModel.junkFilter = filter
                        if let first = viewModel.filteredJunkItems.first,
                           viewModel.focusedJunkID == nil || !viewModel.filteredJunkItems.contains(where: { $0.id == viewModel.focusedJunkID }) {
                            viewModel.focusedJunkID = first.id
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: iconName(for: filter))
                                .font(.caption)
                            Text(filter.title)
                                .font(.callout.weight(isSelected ? .semibold : .regular))
                            Text("\(count)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(
                                    isSelected ? Color.white.opacity(0.24) : Color.secondary.opacity(0.16),
                                    in: Capsule()
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? .white : .primary)
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? Color.clear : Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text("Space hoặc double-click để xem lớn")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Selection & Delete Toolbar
            HStack(spacing: 10) {
                Button("Chọn tất cả mục đang lọc") {
                    viewModel.selectAllFilteredJunk()
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.filteredJunkItems.isEmpty || viewModel.isPerformingAction)

                Button("Bỏ chọn") {
                    viewModel.deselectAllJunk()
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.selectedJunkIDs.isEmpty || viewModel.isPerformingAction)

                Divider()
                    .frame(height: 18)

                if viewModel.selectedJunkIDs.isEmpty {
                    Text("Chưa chọn ảnh nào · Tổng \(viewModel.filteredJunkItems.count) mục đang hiển thị")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 6) {
                        Text("Đã chọn \(viewModel.selectedJunkIDs.count) mục")
                            .font(.callout.weight(.semibold))
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text("Tiết kiệm ~\(Formatters.fileSize(viewModel.selectedJunkBytes))")
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }

                Spacer()

                Button {
                    showDeleteConfirm = true
                } label: {
                    Label(
                        "Chuyển \(viewModel.selectedJunkIDs.count) ảnh vào Đã xóa gần đây",
                        systemImage: "trash.fill"
                    )
                    .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(viewModel.selectedJunkIDs.isEmpty || viewModel.isPerformingAction)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.background)
    }

    // MARK: - Empty States

    private var emptyBeforeScan: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Sẵn sàng dọn ảnh rác")
                .font(.title3.weight(.semibold))
            Text("Chọn phạm vi thời gian hoặc album ở thanh trên rồi bấm \"Quét ngay\" để phát hiện ảnh chụp màn hình, ảnh mờ và video nặng.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Button("Quét ngay") {
                viewModel.startScan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyCleanState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)
            Text("Thư viện rất sạch sẽ!")
                .font(.title3.weight(.semibold))
            Text("Không phát hiện ảnh rác nào trong phạm vi đã quét.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if !viewModel.similarGroups.isEmpty {
                Button("Chuyển sang Ảnh tương tự (\(viewModel.similarGroups.count) nhóm)") {
                    viewModel.selectedTab = .similar
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)
            Text("Không có mục nào trong bộ lọc \"\(viewModel.junkFilter.title)\"")
                .font(.headline)
            Button("Xem tất cả (\(viewModel.junkItems.count))") {
                viewModel.junkFilter = .all
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Space Lightbox Keyboard Monitor

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed: Bool = MainActor.assumeIsolated {
                handleKeyEvent(event)
            }
            return consumed ? nil : event
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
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
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    // MARK: - Helpers

    private func iconName(for filter: JunkFilter) -> String {
        switch filter {
        case .all: return "square.grid.2x2"
        case .category(.screenshot): return "camera.viewfinder"
        case .category(.blurryOrLowQuality): return "aqi.low"
        case .category(.largeVideo): return "video.fill"
        }
    }
}

// MARK: - Isolated Equatable Junk Tile (Anti-Lag: No shadows, 240x240 thumbs)

private struct JunkTileView: View, Equatable {
    let item: JunkItem
    let isSelected: Bool
    let isFocused: Bool
    let viewModel: AppViewModel
    let onToggle: () -> Void
    let onPreview: () -> Void
    let onSearchSimilar: () -> Void
    let onToggleCurated: () -> Void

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
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 162)
                .frame(maxWidth: .infinity)
                .clipped()

                HStack(alignment: .top) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? .red : .white)

                    Spacer()

                    Text(shortCategoryLabel(for: item.category))
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(categoryColor(for: item.category).opacity(0.9), in: Capsule())
                        .foregroundStyle(.white)
                }
                .padding(7)

                VStack {
                    Spacer()
                    HStack {
                        if item.photo.isVideo {
                            Label(Formatters.duration(item.photo.duration), systemImage: "video.fill")
                                .font(.caption2.monospacedDigit().bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.72), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Button(action: onPreview) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption.bold())
                                .padding(6)
                                .background(.black.opacity(0.65), in: Circle())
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
                        .font(.caption.bold().monospacedDigit())
                    Spacer()
                    Text(Formatters.dateTime(item.photo.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(item.reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(item.reason)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(
                    isSelected ? Color.red : (isFocused ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.22)),
                    lineWidth: isSelected ? 2.5 : (isFocused ? 1.5 : 1)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onPreview)
        .onTapGesture(count: 1, perform: onToggle)
        .contextMenu {
            Button("Xem lớn", action: onPreview)
            if !item.photo.isVideo {
                Button("🔍 Tìm ảnh tương tự", action: onSearchSimilar)
            }
            Button("❤️ Thêm / Bỏ khỏi QuaTangEm", action: onToggleCurated)
        }
    }

    private func shortCategoryLabel(for category: JunkCategory) -> String {
        switch category {
        case .screenshot: return "Screenshot"
        case .blurryOrLowQuality: return "Mờ / Thấp"
        case .largeVideo: return "Video nặng"
        }
    }

    private func categoryColor(for category: JunkCategory) -> Color {
        switch category {
        case .screenshot: return .orange
        case .blurryOrLowQuality: return .gray
        case .largeVideo: return .purple
        }
    }
}
