import SwiftUI
@preconcurrency import AppKit
import UniformTypeIdentifiers
import NuoiEmCore

public struct VisualSearchView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var isDropTargeted = false
    @State private var showDeleteConfirm = false

    private let columns = [
        GridItem(.adaptive(minimum: 165, maximum: 195), spacing: 12)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            queryControlPanel
            Divider()

            if !hasActiveQuery {
                emptyNoQueryState
            } else if viewModel.isSearchingVisual && viewModel.visualSearchMatches.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    ProgressView()
                    Text("Đang tìm ảnh tương tự trong bộ nhớ đệm AI...")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.visualSearchMatches.isEmpty {
                emptyNoMatchesState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(viewModel.visualSearchMatches) { match in
                            VisualSearchMatchCell(
                                match: match,
                                fileSizeBytes: viewModel.exactFileSize(for: match.photo),
                                isSelected: viewModel.selectedVisualSearchIDs.contains(match.id),
                                inCurated: viewModel.isInCurated(match.photo.id),
                                viewModel: viewModel
                            )
                            .equatable()
                        }
                    }
                    .padding(16)
                }
            }

            if !viewModel.selectedVisualSearchIDs.isEmpty {
                Divider()
                bulkActionBar
            }
        }
        .onChange(of: viewModel.visualSearchThreshold) { _, _ in
            Task { await viewModel.rerunVisualSearchWithCurrentThreshold() }
        }
        .alert("Xác nhận chuyển vào Đã xóa gần đây", isPresented: $showDeleteConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Chuyển \(viewModel.selectedVisualSearchIDs.count) ảnh", role: .destructive) {
                Task { await viewModel.deleteSelectedVisualSearch() }
            }
        } message: {
            Text(
                "Chuyển \(viewModel.selectedVisualSearchIDs.count) ảnh đã chọn (~\(Formatters.fileSize(selectedMatchesBytes))) vào \"Đã xóa gần đây\" trong Apple Photos? Bạn vẫn có thể khôi phục trong 30 ngày."
            )
        }
    }

    private var hasActiveQuery: Bool {
        viewModel.visualSearchQueryImage != nil || viewModel.visualSearchQueryAssetID != nil
    }

    private var selectedMatchesBytes: Int64 {
        viewModel.visualSearchMatches
            .filter { viewModel.selectedVisualSearchIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, viewModel.exactFileSize(for: $1.photo)) }
    }

    // MARK: - Top Query & Threshold Panel

    private var queryControlPanel: some View {
        HStack(spacing: 16) {
            // Drag-and-drop query image dropzone + active preview
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isDropTargeted ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
                        .frame(width: 92, height: 92)

                    if let queryImage = viewModel.visualSearchQueryImage {
                        Image(nsImage: queryImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 92, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else if let assetID = viewModel.visualSearchQueryAssetID {
                        PhotoThumbnailView(
                            assetID: assetID,
                            targetSize: CGSize(width: 240, height: 240),
                            contentMode: .fill,
                            viewModel: viewModel
                        )
                        .frame(width: 92, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: "photo.badge.plus")
                                .font(.title2)
                                .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
                            Text("Kéo ảnh vào")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(
                            isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                            style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: hasActiveQuery ? [] : [5, 3])
                        )
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("Tìm kiếm bằng hình ảnh (< 0.1s)")
                            .font(.headline)
                        if viewModel.visualSearchQueryAssetID != nil {
                            Text("Từ Thư viện")
                                .font(.caption2.bold())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        } else if viewModel.visualSearchQueryImage != nil {
                            Text("Từ máy tính")
                                .font(.caption2.bold())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.purple.opacity(0.16), in: Capsule())
                                .foregroundStyle(.purple)
                        }
                    }

                    Text("Kéo thả ảnh từ Finder/trình duyệt vào khung này, hoặc chuột phải bất kỳ ảnh nào → \"Tìm ảnh tương tự\".")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Button {
                            chooseQueryImageFromDisk()
                        } label: {
                            Label("Chọn ảnh từ máy...", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        if hasActiveQuery {
                            Button("Xóa ảnh mẫu") {
                                viewModel.visualSearchQueryImage = nil
                                viewModel.visualSearchQueryAssetID = nil
                                viewModel.visualSearchMatches = []
                                viewModel.clearVisualSearchSelection()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding(10)
            .background(
                isDropTargeted ? Color.accentColor.opacity(0.06) : Color(nsColor: .controlBackgroundColor).opacity(0.5),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isDropTargeted ? 2 : 1)
            )
            .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            Spacer(minLength: 8)

            // Live Similarity Threshold Slider
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Ngưỡng giống tối thiểu:")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("\(Int((viewModel.visualSearchThreshold * 100).rounded()))%")
                        .font(.callout.bold().monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }

                HStack(spacing: 8) {
                    Text("50%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Slider(value: $viewModel.visualSearchThreshold, in: 0.50...0.95, step: 0.01)
                        .frame(width: 200)
                    Text("95%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    if viewModel.isSearchingVisual {
                        ProgressView()
                            .controlSize(.small)
                        Text("Đang tìm...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if hasActiveQuery {
                        Text("Tìm thấy \(viewModel.visualSearchMatches.count) ảnh khớp")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(viewModel.visualSearchMatches.isEmpty ? .orange : .green)
                    } else {
                        Text("Cache sẵn sàng: \(viewModel.cacheStats.entryCount) ảnh")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minWidth: 270)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.background)
    }

    // MARK: - Bottom Bulk Action Bar

    private var bulkActionBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("Đã chọn \(viewModel.selectedVisualSearchIDs.count) ảnh")
                    .font(.callout.weight(.semibold).monospacedDigit())
                Text("·")
                    .foregroundStyle(.secondary)
                Text("~\(Formatters.fileSize(selectedMatchesBytes))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Divider()
                .frame(height: 18)

            Button("Chọn tất cả (\(viewModel.visualSearchMatches.count))") {
                viewModel.selectAllVisualSearchMatches()
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isPerformingAction)

            Button("Bỏ chọn") {
                viewModel.clearVisualSearchSelection()
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isPerformingAction)

            Spacer()

            Button {
                Task { await viewModel.addSelectedVisualSearchToCurated() }
            } label: {
                Label("❤️ Thêm vào QuaTangEm", systemImage: "heart.fill")
            }
            .buttonStyle(.bordered)
            .tint(.pink)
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

    private var emptyNoQueryState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 50))
                .foregroundStyle(Color.accentColor.opacity(0.8))
            Text("Tìm mọi ảnh tương tự trong tích tắc")
                .font(.title3.weight(.semibold))
            Text("Kéo thả một bức ảnh bất kỳ vào khung phía trên, bấm \"Chọn ảnh từ máy...\", hoặc chuột phải vào ảnh trong Thư viện / Ảnh tương tự rồi chọn \"🔍 Tìm ảnh tương tự\".")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)

            HStack(spacing: 10) {
                Button {
                    chooseQueryImageFromDisk()
                } label: {
                    Label("Chọn ảnh từ máy...", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if viewModel.cacheStats.entryCount == 0 && !viewModel.isScanning {
                    Button("Quét thư viện để tạo chỉ mục") {
                        viewModel.startScan()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyNoMatchesState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "magnifyingglass.circle")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("Không tìm thấy ảnh nào giống từ \(Int((viewModel.visualSearchThreshold * 100).rounded()))% trở lên")
                .font(.headline)

            if viewModel.cacheStats.entryCount == 0 {
                Text("Thư viện chưa có dữ liệu đặc trưng AI trong cache. Hãy bấm \"Quét ngay\" trước để kích hoạt tìm kiếm tức thì.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                Button("Quét ngay") {
                    viewModel.startScan()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Thử kéo thanh ngưỡng giống xuống thấp hơn để mở rộng kết quả.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if viewModel.visualSearchThreshold > 0.55 {
                    Button("Hạ ngưỡng xuống 55%") {
                        viewModel.visualSearchThreshold = 0.55
                    }
                    .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Open Panel & Drag-and-Drop

    private func chooseQueryImageFromDisk() {
        let panel = NSOpenPanel()
        panel.title = "Chọn ảnh mẫu để tìm kiếm"
        panel.message = "Chọn một ảnh (JPG, PNG, HEIC...) để tìm tất cả ảnh tương tự trong Apple Photos."
        panel.prompt = "Tìm ảnh giống"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]

        if panel.runModal() == .OK, let url = panel.url {
            Task { await viewModel.searchSimilar(toImageFileURL: url) }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        if let fileProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
            fileProvider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else if let str = item as? String {
                    resolvedURL = URL(string: str)
                } else {
                    resolvedURL = nil
                }

                guard let url = resolvedURL else { return }
                Task { @MainActor in
                    await viewModel.searchSimilar(toImageFileURL: url)
                }
            }
            return true
        }

        if let imageProvider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
            imageProvider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                Task { @MainActor in
                    if let image = NSImage(data: data) {
                        await viewModel.searchSimilar(toNSImage: image)
                    }
                }
            }
            return true
        }

        return false
    }
}

// MARK: - Isolated Equatable Visual Search Match Cell (Zero Shadow, 240x240 Thumb)

private struct VisualSearchMatchCell: View, Equatable {
    let match: VisualSearchMatch
    let fileSizeBytes: Int64
    let isSelected: Bool
    let inCurated: Bool
    let viewModel: AppViewModel

    nonisolated static func == (lhs: VisualSearchMatchCell, rhs: VisualSearchMatchCell) -> Bool {
        lhs.match == rhs.match
            && lhs.fileSizeBytes == rhs.fileSizeBytes
            && lhs.isSelected == rhs.isSelected
            && lhs.inCurated == rhs.inCurated
    }

    private var badgeColor: Color {
        if match.similarityPercent >= 85 {
            return .green
        } else if match.similarityPercent >= 70 {
            return .blue
        } else {
            return .orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: match.photo.id,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 160)
                .frame(maxWidth: .infinity)
                .clipped()

                // Top overlays: selection checkbox + vivid similarity % badge
                HStack(alignment: .top) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.white.opacity(0.9))
                        .padding(3)
                        .background(isSelected ? Color.white : Color.black.opacity(0.45), in: Circle())

                    Spacer()

                    Text("\(match.similarityPercent)% giống")
                        .font(.caption2.bold().monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badgeColor.opacity(0.92), in: Capsule())
                        .foregroundStyle(.white)
                }
                .padding(8)

                // Bottom-right quick heart toggle
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            Task { await viewModel.toggleCurated(photoID: match.photo.id) }
                        } label: {
                            Image(systemName: inCurated ? "heart.fill" : "heart")
                                .font(.caption.bold())
                                .padding(6)
                                .background(.black.opacity(0.66), in: Circle())
                                .foregroundStyle(inCurated ? .pink : .white)
                        }
                        .buttonStyle(.plain)
                        .help(inCurated ? "Bỏ khỏi QuaTangEm" : "Thêm vào QuaTangEm")
                    }
                    .padding(8)
                }
            }

            HStack(spacing: 4) {
                Text(Formatters.dateTime(match.photo.creationDate))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(Formatters.fileSize(fileSizeBytes))
                    .font(.caption2.monospacedDigit().weight(.medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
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
            viewModel.previewPhoto = match.photo
        }
        .onTapGesture(count: 1) {
            viewModel.toggleVisualSearchSelection(match.id)
        }
        .contextMenu {
            Button {
                Task { await viewModel.searchSimilar(toAssetID: match.photo.id) }
            } label: {
                Label("🔍 Tìm ảnh giống ảnh này", systemImage: "sparkle.magnifyingglass")
            }

            Button {
                Task { await viewModel.toggleCurated(photoID: match.photo.id) }
            } label: {
                Label(
                    inCurated ? "❤️ Bỏ khỏi QuaTangEm" : "❤️ Thêm vào QuaTangEm",
                    systemImage: inCurated ? "heart.slash" : "heart.fill"
                )
            }

            Button {
                viewModel.sendToCompression(assetIDs: [match.photo.id])
            } label: {
                Label("🗜 Mở trong Nén & Tiết kiệm", systemImage: "arrow.down.right.and.arrow.up.left")
            }

            Divider()

            Button {
                viewModel.previewPhoto = match.photo
            } label: {
                Label("Xem lớn", systemImage: "magnifyingglass")
            }
        }
    }
}
