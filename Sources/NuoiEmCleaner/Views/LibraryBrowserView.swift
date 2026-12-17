import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

public struct LibraryBrowserView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showDeleteConfirm = false

    private let columns = [
        GridItem(.adaptive(minimum: 155, maximum: 185), spacing: 12)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let displayedPhotos = viewModel.filteredLibraryPhotos

        VStack(spacing: 0) {
            topControlsBar(displayedCount: displayedPhotos.count)

            if viewModel.librarySubMode == .category {
                Divider()
                categoryChipStrip
            } else if viewModel.librarySubMode == .people {
                Divider()
                peopleAvatarStrip
            }

            Divider()

            if !viewModel.hasScannedOnce && viewModel.allPhotos.isEmpty && !viewModel.isScanning {
                emptyBeforeScanState
            } else if displayedPhotos.isEmpty {
                emptyFilteredState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(displayedPhotos) { photo in
                            LibraryPhotoCell(
                                photo: photo,
                                fileSizeBytes: viewModel.exactFileSize(for: photo),
                                isSelected: viewModel.selectedLibraryIDs.contains(photo.id),
                                inCurated: viewModel.isInCurated(photo.id),
                                viewModel: viewModel
                            )
                            .equatable()
                        }
                    }
                    .padding(16)
                }
            }

            if !viewModel.selectedLibraryIDs.isEmpty {
                Divider()
                selectionActionBar(displayedPhotos: displayedPhotos)
            }
        }
        .alert("Xác nhận chuyển vào Đã xóa gần đây", isPresented: $showDeleteConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Chuyển \(viewModel.selectedLibraryIDs.count) ảnh", role: .destructive) {
                Task { await viewModel.deleteSelectedLibraryPhotos() }
            }
        } message: {
            Text(
                "Chuyển \(viewModel.selectedLibraryIDs.count) mục đã chọn (~\(Formatters.fileSize(selectedLibraryBytes))) vào \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày."
            )
        }
    }

    private var selectedLibraryBytes: Int64 {
        viewModel.allPhotos
            .filter { viewModel.selectedLibraryIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, viewModel.exactFileSize(for: $1)) }
    }

    // MARK: - Top Controls Bar

    private func topControlsBar(displayedCount: Int) -> some View {
        HStack(spacing: 12) {
            Picker("Chế độ xem", selection: $viewModel.librarySubMode) {
                ForEach(LibrarySubMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)

            Divider()
                .frame(height: 18)

            HStack(spacing: 6) {
                Text("Sắp xếp:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Picker("Sắp xếp", selection: $viewModel.librarySort) {
                    ForEach(LibrarySort.allCases) { sort in
                        Text(sort.rawValue).tag(sort)
                    }
                }
                .labelsHidden()
                .frame(width: 118)
            }

            Divider()
                .frame(height: 18)

            Toggle("Chỉ Video", isOn: $viewModel.libraryVideosOnly)
                .toggleStyle(.checkbox)
                .font(.callout)

            Toggle("Chưa thả tim", isOn: $viewModel.libraryUnfavoritedOnly)
                .toggleStyle(.checkbox)
                .font(.callout)

            Spacer()

            Text("\(displayedCount) mục")
                .font(.callout.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.background)
    }

    // MARK: - Category Chip Strip

    private var categoryChipStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(
                    title: "Tất cả",
                    systemImage: "square.grid.2x2",
                    count: viewModel.allPhotos.count,
                    isSelected: viewModel.selectedCategory == nil
                ) {
                    viewModel.selectedCategory = nil
                }

                ForEach(PhotoCategory.allCases) { category in
                    categoryChip(
                        title: category.displayName,
                        systemImage: category.systemImage,
                        count: viewModel.libraryCount(for: category),
                        isSelected: viewModel.selectedCategory == category
                    ) {
                        viewModel.selectedCategory = category
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func categoryChip(
        title: String,
        systemImage: String,
        count: Int,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption)
                Text(title)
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
                    .stroke(isSelected ? Color.clear : Color.secondary.opacity(0.24), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - People Avatar Strip

    private var peopleAvatarStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Button {
                    viewModel.selectedPersonID = nil
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(viewModel.selectedPersonID == nil ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                                .frame(width: 54, height: 54)
                            Image(systemName: "person.3.fill")
                                .font(.title3)
                                .foregroundStyle(viewModel.selectedPersonID == nil ? Color.accentColor : .secondary)
                        }
                        .overlay(
                            Circle()
                                .stroke(
                                    viewModel.selectedPersonID == nil ? Color.accentColor : Color.secondary.opacity(0.28),
                                    lineWidth: viewModel.selectedPersonID == nil ? 2.5 : 1
                                )
                        )

                        Text("Tất cả mọi người")
                            .font(.caption.weight(viewModel.selectedPersonID == nil ? .semibold : .regular))
                            .lineLimit(1)
                        Text("\(viewModel.allPhotos.count) ảnh")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 96)
                }
                .buttonStyle(.plain)

                if viewModel.personClusters.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "face.smiling")
                            .foregroundStyle(.secondary)
                        Text("Chưa có cụm khuôn mặt nào (cần quét ảnh có ít nhất 2 ảnh cùng 1 người).")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                } else {
                    ForEach(viewModel.personClusters) { cluster in
                        PersonAvatarChip(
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
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Bottom Selection Bar

    private func selectionActionBar(displayedPhotos: [PhotoItem]) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("Đã chọn \(viewModel.selectedLibraryIDs.count) ảnh")
                    .font(.callout.weight(.semibold).monospacedDigit())
                Text("·")
                    .foregroundStyle(.secondary)
                Text("~\(Formatters.fileSize(selectedLibraryBytes))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Divider()
                .frame(height: 18)

            Button("Chọn tất cả (\(displayedPhotos.count))") {
                viewModel.selectAllFilteredLibrary()
            }
            .buttonStyle(.bordered)
            .disabled(displayedPhotos.isEmpty || viewModel.isPerformingAction)

            Button("Bỏ chọn") {
                viewModel.clearLibrarySelection()
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isPerformingAction)

            Spacer()

            Button {
                Task { await viewModel.addSelectedLibraryToCurated() }
            } label: {
                Label("❤️ QuaTangEm", systemImage: "heart.fill")
            }
            .buttonStyle(.bordered)
            .tint(.pink)
            .disabled(viewModel.isPerformingAction)

            Button {
                viewModel.sendToCompression(assetIDs: Array(viewModel.selectedLibraryIDs))
            } label: {
                Label("🗜 Đưa sang Nén", systemImage: "arrow.down.right.and.arrow.up.left")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isPerformingAction)

            Button {
                showDeleteConfirm = true
            } label: {
                Label("Chuyển vào Đã xóa gần đây", systemImage: "trash.fill")
                    .font(.callout.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(viewModel.isPerformingAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Empty States

    private var emptyBeforeScanState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Thư viện ảnh thông minh")
                .font(.title3.weight(.semibold))
            Text("Bấm \"Quét ngay\" ở thanh trên để nạp ảnh, phân loại theo Chủ đề (Người, Đồ ăn, Du lịch, Thú cưng...) và gom nhóm Khuôn mặt offline trên máy.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            Button("Quét ngay") {
                viewModel.startScan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Không có ảnh nào khớp bộ lọc hiện tại")
                .font(.headline)
            Button("Đặt lại bộ lọc") {
                viewModel.librarySubMode = .all
                viewModel.selectedCategory = nil
                viewModel.selectedPersonID = nil
                viewModel.libraryVideosOnly = false
                viewModel.libraryUnfavoritedOnly = false
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Person Avatar Chip with Rename Popover

private struct PersonAvatarChip: View {
    let cluster: PersonCluster
    let isSelected: Bool
    let viewModel: AppViewModel
    let onSelect: () -> Void

    @State private var faceImage: NSImage?
    @State private var showRenamePopover = false
    @State private var draftName: String = ""

    var body: some View {
        VStack(spacing: 5) {
            ZStack(alignment: .bottomTrailing) {
                Button(action: onSelect) {
                    ZStack {
                        Circle()
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .frame(width: 54, height: 54)

                        if let faceImage {
                            Image(nsImage: faceImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 54, height: 54)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "person.fill")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .overlay(
                        Circle()
                            .stroke(
                                isSelected ? Color.accentColor : Color.secondary.opacity(0.28),
                                lineWidth: isSelected ? 2.5 : 1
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
                        .padding(4)
                        .background(Color(nsColor: .windowBackgroundColor), in: Circle())
                        .overlay(
                            Circle()
                                .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                        )
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .help("Đặt tên cho người này")
                .popover(isPresented: $showRenamePopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Đặt tên khuôn mặt")
                            .font(.headline)
                        TextField("Đặt tên (VD: Em yêu)", text: $draftName)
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
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                        .lineLimit(1)
                    Text("\(cluster.photoCount) ảnh")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        }
        .frame(width: 84)
        .task(id: "\(cluster.representativeAssetID)_\(cluster.id)") {
            faceImage = await viewModel.faceThumbnail(
                for: cluster.representativeAssetID,
                faceBox: cluster.representativeFaceBox,
                targetSize: CGSize(width: 140, height: 140)
            )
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
    let inCurated: Bool
    let viewModel: AppViewModel

    nonisolated static func == (lhs: LibraryPhotoCell, rhs: LibraryPhotoCell) -> Bool {
        lhs.photo == rhs.photo
            && lhs.fileSizeBytes == rhs.fileSizeBytes
            && lhs.isSelected == rhs.isSelected
            && lhs.inCurated == rhs.inCurated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: photo.id,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()

                // Top overlays: selection + heart/favorite badges
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.white.opacity(0.9))
                        .padding(3)
                        .background(isSelected ? Color.white : Color.black.opacity(0.45), in: Circle())

                    Spacer()

                    if inCurated {
                        Image(systemName: "heart.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.pink)
                            .padding(5)
                            .background(.black.opacity(0.62), in: Circle())
                    } else if photo.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.yellow)
                            .padding(5)
                            .background(.black.opacity(0.62), in: Circle())
                    }
                }
                .padding(7)

                // Bottom overlays: video duration / Live Photo badge
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        if photo.isVideo {
                            Label(Formatters.duration(photo.duration), systemImage: "video.fill")
                                .font(.caption2.monospacedDigit().bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.72), in: Capsule())
                                .foregroundStyle(.white)
                        } else if photo.isLivePhoto {
                            Text("LIVE")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.72), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }
                    .padding(7)
                }
            }

            HStack(spacing: 4) {
                Text(Formatters.dateTime(photo.creationDate))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(Formatters.fileSize(fileSizeBytes))
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isSelected ? Color.accentColor : Color.secondary.opacity(0.22),
                    lineWidth: isSelected ? 2.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            viewModel.previewPhoto = photo
        }
        .onTapGesture(count: 1) {
            let shiftPressed = NSEvent.modifierFlags.contains(.shift)
            viewModel.handleLibraryTileClick(photoID: photo.id, shiftPressed: shiftPressed)
        }
        .contextMenu {
            Button {
                Task { await viewModel.searchSimilar(toAssetID: photo.id) }
            } label: {
                Label("🔍 Tìm ảnh tương tự", systemImage: "sparkle.magnifyingglass")
            }

            Button {
                Task { await viewModel.toggleCurated(photoID: photo.id) }
            } label: {
                Label(
                    inCurated ? "❤️ Bỏ khỏi QuaTangEm" : "❤️ Thêm vào QuaTangEm",
                    systemImage: inCurated ? "heart.slash" : "heart.fill"
                )
            }

            Button {
                viewModel.sendToCompression(assetIDs: [photo.id])
            } label: {
                Label("🗜 Mở trong Nén & Tiết kiệm", systemImage: "arrow.down.right.and.arrow.up.left")
            }

            Divider()

            Button {
                viewModel.previewPhoto = photo
            } label: {
                Label("Xem lớn", systemImage: "magnifyingglass")
            }
        }
    }
}
