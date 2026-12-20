import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct LibraryBrowserView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showDeleteConfirm = false
    @State private var showMobileCLIPPopover = false

    private let columns = [
        GridItem(.adaptive(minimum: 155, maximum: 185), spacing: DesignTokens.gridSpacing)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let displayedPhotos = viewModel.cachedFilteredLibraryPhotos
        let trimmedQuery = viewModel.librarySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(spacing: 0) {
            topControlsBar(displayedCount: displayedPhotos.count)

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)
            ocrSearchBar
                .coachmarkTarget(.librarySearch)

            if viewModel.librarySubMode == .category {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                categoryChipStrip
            } else if viewModel.librarySubMode == .people {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                peopleAvatarStrip
            }

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            if !viewModel.hasScannedOnce && viewModel.allPhotos.isEmpty && !viewModel.isScanning {
                emptyBeforeScanState
            } else if displayedPhotos.isEmpty {
                emptyFilteredState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: DesignTokens.gridSpacing) {
                        ForEach(displayedPhotos) { photo in
                            LibraryPhotoCell(
                                photo: photo,
                                fileSizeBytes: viewModel.exactFileSize(for: photo),
                                isSelected: viewModel.selectedLibraryIDs.contains(photo.id),
                                inPicked: viewModel.isInCurated(photo.id),
                                matchedOCRSnippet: matchedOCRSnippet(for: photo, query: trimmedQuery),
                                viewModel: viewModel
                            )
                            .equatable()
                        }
                    }
                    .padding(DesignTokens.barHorizontalPadding)
                }
                .background(DesignTokens.canvasBackground)
            }

            if !viewModel.selectedLibraryIDs.isEmpty {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                selectionActionBar(displayedPhotos: displayedPhotos)
            }
        }
        .background(DesignTokens.canvasBackground)
        .onAppear {
            if !displayedPhotos.isEmpty {
                viewModel.prefetchThumbnails(
                    assetIDs: Array(displayedPhotos.prefix(48).map(\.id)),
                    targetSize: DesignTokens.thumbnailTargetSize
                )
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
                    "Chuyển \(viewModel.selectedLibraryIDs.count) ảnh",
                    "Move \(viewModel.selectedLibraryIDs.count) items"
                ),
                role: .destructive
            ) {
                Task { await viewModel.deleteSelectedLibraryPhotos() }
            }
        } message: {
            Text(
                viewModel.isFolderScope
                    ? viewModel.t(
                        "Chuyển \(viewModel.selectedLibraryIDs.count) tệp đã chọn (~\(Formatters.fileSize(viewModel.selectedLibraryBytes))) vào Thùng rác macOS? Bạn có thể khôi phục từ Thùng rác.",
                        "Move \(viewModel.selectedLibraryIDs.count) selected files (~\(Formatters.fileSize(viewModel.selectedLibraryBytes))) to macOS Trash? You can restore them from Trash."
                    )
                    : viewModel.t(
                        "Chuyển \(viewModel.selectedLibraryIDs.count) mục đã chọn (~\(Formatters.fileSize(viewModel.selectedLibraryBytes))) vào \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày.",
                        "Move \(viewModel.selectedLibraryIDs.count) selected items (~\(Formatters.fileSize(viewModel.selectedLibraryBytes))) to \"Recently Deleted\" in Apple Photos? You can restore them within 30 days."
                    )
            )
        }
    }

    // MARK: - Top Controls Bar

    private func topControlsBar(displayedCount: Int) -> some View {
        FlowLayout(spacing: 10, lineSpacing: 8) {
            Picker(viewModel.t("Chế độ xem", "View Mode"), selection: $viewModel.librarySubMode) {
                ForEach(LibrarySubMode.allCases) { mode in
                    Text(mode.title(lang: viewModel.appLanguage)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 250)

            HStack(spacing: 6) {
                Text(viewModel.t("Sắp xếp:", "Sort:"))
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .noWrap()
                Picker(viewModel.t("Sắp xếp", "Sort"), selection: $viewModel.librarySort) {
                    ForEach(LibrarySort.allCases) { sort in
                        Text(sort.title(lang: viewModel.appLanguage)).tag(sort)
                    }
                }
                .labelsHidden()
                .frame(width: 118)
            }

            Toggle(viewModel.t("Chỉ Video", "Videos Only"), isOn: $viewModel.libraryVideosOnly)
                .toggleStyle(.checkbox)
                .font(.callout)
                .noWrap()

            Toggle(viewModel.t("Chưa thả tim", "Unfavorited"), isOn: $viewModel.libraryUnfavoritedOnly)
                .toggleStyle(.checkbox)
                .font(.callout)
                .noWrap()

            Text(viewModel.t("\(displayedCount) mục", "\(displayedCount) items"))
                .font(.callout.weight(.semibold))
                .foregroundStyle(DesignTokens.secondaryText)
                .tabularDigits()
                .noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - OCR & Semantic Search Bar

    private var ocrSearchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                TextField(
                    viewModel.t(
                        "Tìm chữ (OCR), cảnh vật (biển, cafe, hóa đơn) hoặc tên người...",
                        "Search OCR text, scenes (beach, coffee, receipt), or people..."
                    ),
                    text: $viewModel.librarySearchQuery
                )
                .textFieldStyle(.roundedBorder)

                if !viewModel.librarySearchQuery.isEmpty {
                    Button {
                        viewModel.librarySearchQuery = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .padding(5)
                            .foregroundStyle(DesignTokens.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.t("Xóa từ khóa tìm kiếm", "Clear search query"))
                }
            }
            .frame(maxWidth: 460)

            Spacer()

            Button {
                showMobileCLIPPopover.toggle()
            } label: {
                StudioBadge(
                    viewModel.t("AI Tìm kiếm: Offline", "Offline AI Search"),
                    tint: DesignTokens.keep
                )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showMobileCLIPPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(viewModel.t("Tìm kiếm AI offline tích hợp", "Built-in Offline AI Search"))
                        .font(.headline)
                    Text(
                        viewModel.t(
                            "Chạy 100% trên máy bằng Apple Vision, không gửi ảnh ra ngoài:\n• Chữ trong ảnh (OCR Tiếng Việt / Anh)\n• Cảnh vật (biển, hoàng hôn, hồ bơi, cafe, đồ ăn, hóa đơn, tài liệu, xe, mèo, chó...)\n• Lọc số người: \"không có người\", \"1 người\", \"2 người\"\n• Tên người đã lưu trong Chọn People",
                            "Runs 100% on-device using Apple Vision, zero cloud uploads:\n• In-photo text (Vietnamese / English OCR)\n• Scenes (beach, sunset, pool, coffee, food, receipt, document, car, cat, dog...)\n• People-count filters: \"no people\", \"1 person\", \"2 people\"\n• Custom names saved in People Linker"
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 330, alignment: .leading)
                }
                .padding(14)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 8)
        .background(DesignTokens.panelBackground)
    }

    private func matchedOCRSnippet(for photo: PhotoItem, query: String) -> String? {
        VisionAnalyzerService.matchedOCRSnippet(for: photo, query: query)
    }

    // MARK: - Category Chip Strip

    private var categoryChipStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                QuietFilterChip(
                    title: viewModel.t("Tất cả", "All"),
                    count: viewModel.allPhotos.count,
                    isSelected: viewModel.selectedCategory == nil
                ) {
                    viewModel.selectedCategory = nil
                }

                ForEach(PhotoCategory.allCases) { category in
                    QuietFilterChip(
                        title: category.displayName,
                        count: viewModel.libraryCount(for: category),
                        isSelected: viewModel.selectedCategory == category
                    ) {
                        viewModel.selectedCategory = category
                    }
                }
            }
            .padding(.horizontal, DesignTokens.barHorizontalPadding)
            .padding(.vertical, 8)
        }
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Spacious 80x80 People Strip + "Chọn People" Studio Launcher

    private var peopleAvatarStrip: some View {
        let clusters = viewModel.effectivePersonClusters

        return HStack(spacing: 12) {
            // Prominent Studio Launcher
            Button {
                viewModel.openPeopleStudio(initialClusterID: viewModel.selectedPersonID)
            } label: {
                VStack(spacing: 4) {
                    Text("Chọn People")
                        .font(.callout.weight(.bold))
                        .foregroundStyle(Color.white)
                    Text("Gom & Link A+B")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                }
                .frame(width: 112, height: 108)
                .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            }
            .buttonStyle(.plain)
            .help("Mở Studio Chọn People để liên kết chính xác nhiều góc mặt của cùng 1 người")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // All people reset card
                    Button {
                        viewModel.selectedPersonID = nil
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(
                                        viewModel.selectedPersonID == nil
                                            ? DesignTokens.accent.opacity(0.16)
                                            : DesignTokens.canvasBackground
                                    )
                                    .frame(width: 80, height: 80)
                                Text(viewModel.t("Tất cả", "All"))
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(
                                        viewModel.selectedPersonID == nil
                                            ? DesignTokens.accent
                                            : DesignTokens.secondaryText
                                    )
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(
                                        viewModel.selectedPersonID == nil ? DesignTokens.accent : DesignTokens.hairline,
                                        lineWidth: viewModel.selectedPersonID == nil ? 2 : 1
                                    )
                            )

                            Text(viewModel.t("Mọi người", "Everyone"))
                                .font(.caption.weight(viewModel.selectedPersonID == nil ? .semibold : .medium))
                                .foregroundStyle(DesignTokens.primaryText)
                                .lineLimit(1)
                            Text(viewModel.t("\(viewModel.allPhotos.count) ảnh", "\(viewModel.allPhotos.count) items"))
                                .font(.caption2)
                                .foregroundStyle(DesignTokens.secondaryText)
                                .tabularDigits()
                        }
                        .frame(width: 88)
                    }
                    .buttonStyle(.plain)

                    if clusters.isEmpty {
                        Text("Chưa có nhóm khuôn mặt — bấm \"Chọn People\" bên trái để tự chọn và gom khuôn mặt.")
                            .font(.callout)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .padding(.horizontal, 12)
                    } else {
                        ForEach(clusters) { cluster in
                            LibraryPersonFaceCard(
                                cluster: cluster,
                                isSelected: viewModel.selectedPersonID == cluster.id,
                                viewModel: viewModel,
                                onSelect: {
                                    viewModel.selectedPersonID = (viewModel.selectedPersonID == cluster.id) ? nil : cluster.id
                                }
                            )
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Bottom Selection Bar

    private func selectionActionBar(displayedPhotos: [PhotoItem]) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            HStack(spacing: 6) {
                Text(viewModel.t("Đã chọn \(viewModel.selectedLibraryIDs.count) ảnh", "\(viewModel.selectedLibraryIDs.count) selected"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .tabularDigits()
                    .noWrap()
                Text("·")
                    .foregroundStyle(DesignTokens.secondaryText)
                Text("~\(Formatters.fileSize(viewModel.selectedLibraryBytes))")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
                    .noWrap()
            }

            Button(viewModel.t("Chọn tất cả (\(displayedPhotos.count))", "Select All (\(displayedPhotos.count))")) {
                viewModel.selectAllFilteredLibrary()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(displayedPhotos.isEmpty || viewModel.isPerformingAction)

            Button(viewModel.t("Bỏ chọn", "Deselect")) {
                viewModel.clearLibrarySelection()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.isPerformingAction)

            Button(viewModel.t("Thêm vào Chọn ảnh & Video", "Add to Story & Video")) {
                Task { await viewModel.addSelectedLibraryToCurated() }
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.isPerformingAction)

            Button(viewModel.t("Đưa sang Nén", "Send to Compress")) {
                viewModel.sendToCompression(assetIDs: Array(viewModel.selectedLibraryIDs))
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.isPerformingAction)

            Button(
                viewModel.isFolderScope
                    ? viewModel.t("Chuyển vào Thùng rác macOS", "Move to macOS Trash")
                    : viewModel.t("Chuyển vào Đã xóa gần đây", "Move to Recently Deleted")
            ) {
                showDeleteConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.destructive)
            .noWrap()
            .disabled(viewModel.isPerformingAction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Empty States

    private var emptyBeforeScanState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(viewModel.t("Thư viện ảnh thông minh", "Smart Photo Library"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignTokens.primaryText)
            Text(
                viewModel.t(
                    "Bấm \"Quét ngay\" ở thanh trên để nạp ảnh, phân loại theo Chủ đề (Người, Đồ ăn, Du lịch, Thú cưng...) và gom nhóm Khuôn mặt offline trên máy.",
                    "Click \"Scan Now\" above to index photos, categorize scenes (People, Food, Travel, Pets...), and cluster faces offline on-device."
                )
            )
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            Button(viewModel.t("Quét ngay", "Scan Now")) {
                viewModel.startScan()
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Không có ảnh nào khớp bộ lọc hiện tại")
                .font(.headline)
                .foregroundStyle(DesignTokens.primaryText)
            Button(viewModel.t("Đặt lại bộ lọc", "Reset Filters")) {
                viewModel.librarySubMode = .all
                viewModel.selectedCategory = nil
                viewModel.selectedPersonID = nil
                viewModel.libraryVideosOnly = false
                viewModel.libraryUnfavoritedOnly = false
                viewModel.librarySearchQuery = ""
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Spacious 80x80 Rounded-Square Face Card with Rename Popover

private struct LibraryPersonFaceCard: View {
    let cluster: PersonCluster
    let isSelected: Bool
    let viewModel: AppViewModel
    let onSelect: () -> Void

    @State private var faceImage: NSImage?
    @State private var showRenamePopover = false
    @State private var draftName: String = ""
    private let thumbSize = CGSize(width: 220, height: 220)

    var body: some View {
        let displayImage = faceImage ?? viewModel.cachedFaceThumbnail(
            for: cluster.representativeAssetID,
            faceBox: cluster.representativeFaceBox,
            targetSize: thumbSize
        )

        VStack(spacing: 5) {
            ZStack(alignment: .bottomTrailing) {
                Button(action: onSelect) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(DesignTokens.cardSurface)
                            .frame(width: 80, height: 80)

                        if let displayImage {
                            Image(nsImage: displayImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 80, height: 80)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            Text(String(cluster.displayName.prefix(1)).uppercased())
                                .font(.title3.weight(.bold))
                                .foregroundStyle(DesignTokens.secondaryText)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                isSelected ? DesignTokens.accent : DesignTokens.hairline,
                                lineWidth: isSelected ? 2.2 : 1
                            )
                    )
                }
                .buttonStyle(.plain)

                Button {
                    draftName = cluster.displayName
                    showRenamePopover = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 9, weight: .bold))
                        .padding(5)
                        .background(DesignTokens.cardSurface, in: Circle())
                        .overlay(
                            Circle()
                                .stroke(DesignTokens.hairline, lineWidth: 1)
                        )
                        .foregroundStyle(DesignTokens.primaryText)
                }
                .buttonStyle(.plain)
                .padding(4)
                .help("Đặt tên cho người này")
                .popover(isPresented: $showRenamePopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Đặt tên khuôn mặt")
                            .font(.headline)
                        TextField("Nhập tên...", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                            .onSubmit {
                                commitRename()
                            }
                        HStack {
                            Spacer()
                            Button("Hủy") {
                                showRenamePopover = false
                            }
                            .buttonStyle(.bordered)
                            Button("Lưu") {
                                commitRename()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(14)
                }
            }

            Button(action: onSelect) {
                VStack(spacing: 1) {
                    Text(cluster.displayName)
                        .font(.caption.weight(isSelected ? .bold : .semibold))
                        .foregroundStyle(isSelected ? DesignTokens.accent : DesignTokens.primaryText)
                        .lineLimit(1)
                    Text("\(cluster.photoCount) ảnh")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .tabularDigits()
                }
            }
            .buttonStyle(.plain)
        }
        .frame(width: 88)
        .task(id: "\(cluster.representativeAssetID)_\(cluster.id)") {
            if let cached = viewModel.cachedFaceThumbnail(
                for: cluster.representativeAssetID,
                faceBox: cluster.representativeFaceBox,
                targetSize: thumbSize
            ) {
                faceImage = cached
                return
            }
            faceImage = nil
            let loaded = await viewModel.faceThumbnail(
                for: cluster.representativeAssetID,
                faceBox: cluster.representativeFaceBox,
                targetSize: thumbSize
            )
            if !Task.isCancelled {
                faceImage = loaded
            }
        }
    }

    private func commitRename() {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        showRenamePopover = false
        Task {
            await viewModel.renamePerson(clusterID: cluster.id, name: trimmed)
        }
    }
}

// MARK: - Isolated Equatable Library Cell (Zero Shadow, 240x240 Thumb)

private struct LibraryPhotoCell: View, Equatable {
    let photo: PhotoItem
    let fileSizeBytes: Int64
    let isSelected: Bool
    let inPicked: Bool
    let matchedOCRSnippet: String?
    let viewModel: AppViewModel

    nonisolated static func == (lhs: LibraryPhotoCell, rhs: LibraryPhotoCell) -> Bool {
        lhs.photo == rhs.photo
            && lhs.fileSizeBytes == rhs.fileSizeBytes
            && lhs.isSelected == rhs.isSelected
            && lhs.inPicked == rhs.inPicked
            && lhs.matchedOCRSnippet == rhs.matchedOCRSnippet
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: photo.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()

                // Top overlays: selection indicator + story-pick heart toggle
                HStack(alignment: .top, spacing: 4) {
                    Circle()
                        .fill(isSelected ? DesignTokens.accent : Color.black.opacity(0.42))
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.92), lineWidth: 1.2)
                        )
                        .overlay {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }

                    Spacer()

                    if !photo.isVideo {
                        Button {
                            viewModel.toggleStoryPick(photoID: photo.id)
                        } label: {
                            Image(systemName: inPicked ? "heart.fill" : "heart")
                                .font(.caption2.weight(.semibold))
                                .padding(5)
                                .background(.black.opacity(0.64), in: Circle())
                                .foregroundStyle(inPicked ? DesignTokens.favorite : .white)
                        }
                        .buttonStyle(.plain)
                        .help(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video")
                    }
                }
                .padding(7)

                // Bottom overlays: video duration / Live Photo badge
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        if photo.isVideo {
                            Text("Video \(Formatters.duration(photo.duration))")
                                .font(.caption2.weight(.semibold))
                                .tabularDigits()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)
                        } else if photo.isLivePhoto {
                            Text("LIVE")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }
                    .padding(7)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(Formatters.dateOnly(photo.creationDate))
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                        .tabularDigits()
                    Spacer(minLength: 4)
                    Text(Formatters.fileSize(fileSizeBytes))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .tabularDigits()
                }

                if let snippet = matchedOCRSnippet {
                    Text("OCR: \(snippet)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DesignTokens.accent)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(DesignTokens.cardSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(
                    isSelected ? DesignTokens.accent : DesignTokens.hairline,
                    lineWidth: isSelected ? 2 : 1
                )
        )
        .contentShape(Rectangle())
        .instantClick(
            onSingleClick: {
                let shiftPressed = NSEvent.modifierFlags.contains(.shift)
                viewModel.handleLibraryTileClick(photoID: photo.id, shiftPressed: shiftPressed)
            },
            onDoubleClick: {
                viewModel.previewPhoto = photo
            }
        )
        .contextMenu {
            Button("Tìm ảnh tương tự") {
                Task { await viewModel.searchSimilar(toAssetID: photo.id) }
            }

            if !photo.isVideo {
                Button(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video") {
                    viewModel.toggleStoryPick(photoID: photo.id)
                }
            }

            Button("Mở trong Nén & Tiết kiệm") {
                viewModel.sendToCompression(assetIDs: [photo.id])
            }

            Divider()

            Button("Xem lớn") {
                viewModel.previewPhoto = photo
            }
        }
    }
}
