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
                .coachmarkTarget(.visualSearchDropzone)
            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            if !hasActiveQuery {
                emptyNoQueryState
            } else if viewModel.isSearchingVisual && viewModel.visualSearchMatches.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Text("Đang tìm ảnh tương tự trong bộ nhớ đệm...")
                        .font(.callout)
                        .foregroundStyle(DesignTokens.secondaryText)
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
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                bulkActionBar
            }
        }
        .background(DesignTokens.canvasBackground)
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
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                        .fill(isDropTargeted ? DesignTokens.accent.opacity(0.14) : DesignTokens.cardSurface)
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
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(isDropTargeted ? DesignTokens.accent : DesignTokens.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(6)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                        .strokeBorder(
                            isDropTargeted ? DesignTokens.accent : DesignTokens.hairline,
                            style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: hasActiveQuery ? [] : [5, 3])
                        )
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(viewModel.t("Tìm kiếm bằng hình ảnh", "Reverse Visual Search"))
                            .font(.headline)
                            .foregroundStyle(DesignTokens.primaryText)
                        if viewModel.visualSearchQueryAssetID != nil {
                            StudioBadge(viewModel.t("Từ Thư viện", "From Library"), tint: DesignTokens.accent)
                        } else if viewModel.visualSearchQueryImage != nil {
                            StudioBadge(viewModel.t("Từ máy tính", "From Disk"), tint: DesignTokens.accentViolet)
                        }
                    }

                    Text(
                        viewModel.t(
                            "Kéo thả ảnh vào khung bên trái, chọn ảnh từ máy, hoặc chuột phải ảnh bất kỳ để tìm ảnh tương tự.",
                            "Drop an image on the left, choose one from disk, or right-click any photo to find visually similar matches."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .lineLimit(2)

                    HStack(spacing: 8) {
                        Button {
                            chooseQueryImageFromDisk()
                        } label: {
                            Text(viewModel.t("Chọn ảnh từ máy...", "Choose Image..."))
                                .font(.caption.weight(.semibold))
                                .noWrap()
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                                .foregroundStyle(Color.white)
                        }
                        .buttonStyle(.plain)

                        if hasActiveQuery {
                            Button(viewModel.t("Xóa ảnh mẫu", "Clear Query")) {
                                viewModel.visualSearchQueryImage = nil
                                viewModel.visualSearchQueryAssetID = nil
                                viewModel.visualSearchMatches = []
                                viewModel.clearVisualSearchSelection()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .noWrap()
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
                        .foregroundStyle(DesignTokens.secondaryText)
                    StudioBadge("\(Int((viewModel.visualSearchThreshold * 100).rounded()))%", tint: DesignTokens.accent)
                }

                HStack(spacing: 8) {
                    Text("50%")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.tertiaryText)
                        .tabularDigits()
                    Slider(
                        value: Binding(
                            get: { viewModel.visualSearchThreshold },
                            set: { viewModel.scheduleVisualSearchThresholdUpdate($0) }
                        ),
                        in: 0.50...0.95,
                        step: 0.01
                    )
                    .frame(width: 196)
                    Text("95%")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.tertiaryText)
                        .tabularDigits()
                }

                if viewModel.isSearchingVisual {
                    Text("Đang tìm...")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                } else if hasActiveQuery {
                    Text("Tìm thấy \(viewModel.visualSearchMatches.count) ảnh khớp")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(viewModel.visualSearchMatches.isEmpty ? DesignTokens.warning : DesignTokens.keep)
                        .tabularDigits()
                } else {
                    Text("Cache sẵn sàng: \(viewModel.cacheStats.entryCount) ảnh")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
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
        FlowLayout(spacing: 8, lineSpacing: 8) {
            HStack(spacing: 6) {
                Text(viewModel.t("Đã chọn \(viewModel.selectedVisualSearchIDs.count) ảnh", "\(viewModel.selectedVisualSearchIDs.count) selected"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .tabularDigits()
                    .noWrap()
                Text("·")
                    .foregroundStyle(DesignTokens.secondaryText)
                Text("~\(Formatters.fileSize(selectedMatchesBytes))")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
                    .noWrap()
            }

            Button(viewModel.t("Chọn tất cả (\(viewModel.visualSearchMatches.count))", "Select All (\(viewModel.visualSearchMatches.count))")) {
                viewModel.selectAllVisualSearchMatches()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.isPerformingAction)

            Button(viewModel.t("Bỏ chọn", "Deselect")) {
                viewModel.clearVisualSearchSelection()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.isPerformingAction)

            Button(viewModel.t("Thêm vào Chọn ảnh & Video", "Add to Story & Video")) {
                Task { await viewModel.addSelectedVisualSearchToCurated() }
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.isPerformingAction)

            Button(viewModel.t("Chuyển vào Đã xóa gần đây", "Move to Recently Deleted")) {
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

    private var emptyNoQueryState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Tìm ảnh tương tự trong tích tắc")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignTokens.primaryText)
            Text("Kéo thả một ảnh bất kỳ vào khung phía trên, bấm \"Chọn ảnh từ máy...\", hoặc chuột phải vào ảnh trong Thư viện hay Ảnh tương tự rồi chọn \"Tìm ảnh tương tự\".")
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)

            HStack(spacing: 10) {
                Button {
                    chooseQueryImageFromDisk()
                } label: {
                    Text("Chọn ảnh từ máy...")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)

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
                .foregroundStyle(DesignTokens.primaryText)

            if viewModel.cacheStats.entryCount == 0 {
                Text("Thư viện chưa có dữ liệu đặc trưng trong cache. Hãy bấm \"Quét\" trước để kích hoạt tìm kiếm tức thì.")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                Button("Quét ngay") {
                    viewModel.startScan()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Thử kéo thanh ngưỡng giống xuống thấp hơn để mở rộng kết quả.")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                if viewModel.visualSearchThreshold > 0.55 {
                    Button("Hạ ngưỡng xuống 55%") {
                        viewModel.scheduleVisualSearchThresholdUpdate(0.55)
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

                HStack(alignment: .top) {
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

                    Text("\(match.similarityPercent)% giống")
                        .font(.caption2.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(badgeColor.opacity(0.94), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)
                }
                .padding(7)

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
                                .background(.black.opacity(0.66), in: Circle())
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
                    .foregroundStyle(DesignTokens.secondaryText)
                    .lineLimit(1)
                    .tabularDigits()
                Spacer(minLength: 4)
                Text(Formatters.fileSize(fileSizeBytes))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .tabularDigits()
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
                viewModel.toggleVisualSearchSelection(match.id)
            },
            onDoubleClick: {
                viewModel.previewPhoto = match.photo
            }
        )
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
