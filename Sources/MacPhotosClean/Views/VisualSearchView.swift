import SwiftUI
@preconcurrency import AppKit
import UniformTypeIdentifiers
import MacPhotosCore

public struct VisualSearchView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var isDropTargeted = false
    @State private var showDeleteConfirm = false

    private let columns = [
        GridItem(.adaptive(minimum: 165, maximum: 195), spacing: DesignTokens.gridSpacing)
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
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Text("Đang tìm ảnh tương tự trong bộ nhớ đệm...")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.visualSearchMatches.isEmpty {
                emptyNoMatchesState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: DesignTokens.gridSpacing) {
                        ForEach(viewModel.visualSearchMatches) { match in
                            VisualSearchMatchCell(
                                match: match,
                                fileSizeBytes: viewModel.exactFileSize(for: match.photo),
                                isSelected: viewModel.selectedVisualSearchIDs.contains(match.id),
                                inPicked: viewModel.isInCurated(match.photo.id),
                                viewModel: viewModel
                            )
                            .equatable()
                        }
                    }
                    .padding(DesignTokens.barHorizontalPadding)
                }
                .background(DesignTokens.canvasBackground)
            }

            if !viewModel.selectedVisualSearchIDs.isEmpty {
                Divider()
                bulkActionBar
            }
        }
        .background(DesignTokens.canvasBackground)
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
            // Drag-and-drop query dropzone + preview (flat, no nested card chrome)
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                        .fill(isDropTargeted ? DesignTokens.accent.opacity(0.10) : DesignTokens.canvasBackground)
                        .frame(width: 84, height: 84)

                    if let queryImage = viewModel.visualSearchQueryImage {
                        Image(nsImage: queryImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
                    } else if let assetID = viewModel.visualSearchQueryAssetID {
                        PhotoThumbnailView(
                            assetID: assetID,
                            targetSize: DesignTokens.thumbnailTargetSize,
                            contentMode: .fill,
                            viewModel: viewModel
                        )
                        .frame(width: 84, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
                    } else {
                        Text("Kéo ảnh vào")
                            .font(.caption2)
                            .foregroundStyle(isDropTargeted ? DesignTokens.accent : .secondary)
                            .multilineTextAlignment(.center)
                            .padding(6)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                        .strokeBorder(
                            isDropTargeted ? DesignTokens.accent : DesignTokens.hairline,
                            style: StrokeStyle(lineWidth: isDropTargeted ? 1.8 : 1, dash: hasActiveQuery ? [] : [5, 3])
                        )
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Tìm kiếm bằng hình ảnh")
                            .font(.headline)
                        if viewModel.visualSearchQueryAssetID != nil {
                            Text("Từ Thư viện")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(DesignTokens.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(DesignTokens.accent)
                        } else if viewModel.visualSearchQueryImage != nil {
                            Text("Từ máy tính")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(DesignTokens.mutedTagBackground, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Kéo thả ảnh vào khung bên trái, chọn ảnh từ máy, hoặc chuột phải ảnh bất kỳ để tìm ảnh tương tự.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Button("Chọn ảnh từ máy...") {
                            chooseQueryImageFromDisk()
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
            .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            Spacer(minLength: 8)

            // Live Similarity Threshold Slider
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Ngưỡng giống tối thiểu:")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("\(Int((viewModel.visualSearchThreshold * 100).rounded()))%")
                        .font(.callout.weight(.semibold))
                        .tabularDigits()
                        .foregroundStyle(DesignTokens.accent)
                }

                HStack(spacing: 8) {
                    Text("50%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .tabularDigits()
                    Slider(value: $viewModel.visualSearchThreshold, in: 0.50...0.95, step: 0.01)
                        .frame(width: 196)
                    Text("95%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .tabularDigits()
                }

                if viewModel.isSearchingVisual {
                    Text("Đang tìm...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if hasActiveQuery {
                    Text("Tìm thấy \(viewModel.visualSearchMatches.count) ảnh khớp")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(viewModel.visualSearchMatches.isEmpty ? DesignTokens.warning : DesignTokens.keep)
                        .tabularDigits()
                } else {
                    Text("Cache sẵn sàng: \(viewModel.cacheStats.entryCount) ảnh")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .tabularDigits()
                }
            }
            .frame(minWidth: 260)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 12)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Bottom Bulk Action Bar

    private var bulkActionBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("Đã chọn \(viewModel.selectedVisualSearchIDs.count) ảnh")
                    .font(.callout.weight(.semibold))
                    .tabularDigits()
                Text("·")
                    .foregroundStyle(.secondary)
                Text("~\(Formatters.fileSize(selectedMatchesBytes))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .tabularDigits()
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

            Button("Thêm vào Chọn ảnh & Video") {
                Task { await viewModel.addSelectedVisualSearchToCurated() }
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isPerformingAction)

            Button("Chuyển vào Đã xóa gần đây") {
                showDeleteConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.destructive)
            .disabled(viewModel.isPerformingAction)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(.bar)
    }

    // MARK: - Empty States

    private var emptyNoQueryState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Tìm ảnh tương tự trong tích tắc")
                .font(.title3.weight(.semibold))
            Text("Kéo thả một ảnh bất kỳ vào khung phía trên, bấm \"Chọn ảnh từ máy...\", hoặc chuột phải vào ảnh trong Thư viện hay Ảnh tương tự rồi chọn \"Tìm ảnh tương tự\".")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)

            HStack(spacing: 10) {
                Button("Chọn ảnh từ máy...") {
                    chooseQueryImageFromDisk()
                }
                .buttonStyle(.borderedProminent)

                if viewModel.cacheStats.entryCount == 0 && !viewModel.isScanning {
                    Button("Quét thư viện để tạo chỉ mục") {
                        viewModel.startScan()
                    }
                    .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyNoMatchesState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Không tìm thấy ảnh nào giống từ \(Int((viewModel.visualSearchThreshold * 100).rounded()))% trở lên")
                .font(.headline)

            if viewModel.cacheStats.entryCount == 0 {
                Text("Thư viện chưa có dữ liệu đặc trưng trong cache. Hãy bấm \"Quét\" trước để kích hoạt tìm kiếm tức thì.")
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
    let inPicked: Bool
    let viewModel: AppViewModel

    nonisolated static func == (lhs: VisualSearchMatchCell, rhs: VisualSearchMatchCell) -> Bool {
        lhs.match == rhs.match
            && lhs.fileSizeBytes == rhs.fileSizeBytes
            && lhs.isSelected == rhs.isSelected
            && lhs.inPicked == rhs.inPicked
    }

    private var badgeColor: Color {
        if match.similarityPercent >= 85 {
            return DesignTokens.keep
        } else if match.similarityPercent >= 70 {
            return DesignTokens.accent
        } else {
            return DesignTokens.warning
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: match.photo.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 160)
                .frame(maxWidth: .infinity)
                .clipped()

                // Top overlays: selection indicator + similarity % badge
                HStack(alignment: .top) {
                    Circle()
                        .fill(isSelected ? DesignTokens.accent : Color.black.opacity(0.38))
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.9), lineWidth: 1.2)
                        )
                        .overlay {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }

                    Spacer()

                    Text("\(match.similarityPercent)% giống")
                        .font(.caption2.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(badgeColor.opacity(0.92), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)
                }
                .padding(7)

                // Bottom-right quick heart toggle
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            viewModel.toggleStoryPick(photoID: match.photo.id)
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
                    .padding(7)
                }
            }

            HStack(spacing: 4) {
                Text(Formatters.dateOnly(match.photo.creationDate))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .tabularDigits()
                Spacer(minLength: 4)
                Text(Formatters.fileSize(fileSizeBytes))
                    .font(.caption2.weight(.medium))
                    .tabularDigits()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(DesignTokens.panelBackground)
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
        .onTapGesture(count: 2) {
            viewModel.previewPhoto = match.photo
        }
        .onTapGesture(count: 1) {
            viewModel.toggleVisualSearchSelection(match.id)
        }
        .contextMenu {
            Button("Tìm ảnh giống ảnh này") {
                Task { await viewModel.searchSimilar(toAssetID: match.photo.id) }
            }

            Button(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video") {
                viewModel.toggleStoryPick(photoID: match.photo.id)
            }

            Button("Mở trong Nén & Tiết kiệm") {
                viewModel.sendToCompression(assetIDs: [match.photo.id])
            }

            Divider()

            Button("Xem lớn") {
                viewModel.previewPhoto = match.photo
            }
        }
    }
}
