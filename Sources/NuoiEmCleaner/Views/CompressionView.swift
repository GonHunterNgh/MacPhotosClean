import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

public struct CompressionView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showCompressConfirm = false
    @State private var previewCompareMode: PreviewCompareMode = .split
    @State private var splitRatio: CGFloat = 0.5

    private enum PreviewCompareMode: String, CaseIterable, Identifiable {
        case split = "Kéo so sánh"
        case original = "Bản gốc"
        case compressed = "Sau nén"

        var id: String { rawValue }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 185, maximum: 220), spacing: 12)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let candidates = viewModel.filteredCompressionCandidates
        let savings = viewModel.estimatedTotalCompressionSavings()

        VStack(spacing: 0) {
            topControlsBar

            if viewModel.isCompressing, let progress = viewModel.compressionProgress {
                Divider()
                compressionProgressBanner(progress)
            } else if let result = viewModel.lastCompressionResult {
                Divider()
                lastResultBanner(result)
            }

            if viewModel.isLoadingCompressionPreview || viewModel.compressionPreview != nil {
                Divider()
                beforeAfterPreviewStrip
            }

            Divider()

            if candidates.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(candidates) { item in
                            let originalBytes = viewModel.exactFileSize(for: item)
                            let estimatedBytes = viewModel.estimatedCompressedBytes(for: item)
                            CompressionCandidateCell(
                                item: item,
                                originalBytes: originalBytes,
                                estimatedBytes: estimatedBytes,
                                isSelected: viewModel.selectedCompressionIDs.contains(item.id),
                                isSkippedLivePhoto: viewModel.skipLivePhotosInCompression && item.isLivePhoto,
                                isPreviewing: viewModel.compressionPreview?.assetID == item.id,
                                viewModel: viewModel
                            )
                            .equatable()
                        }
                    }
                    .padding(16)
                }
            }

            Divider()
            bottomActionBar(candidatesCount: candidates.count, savings: savings)
        }
        .task {
            await viewModel.loadCompressionCandidatesIfNeeded()
        }
        .onChange(of: viewModel.compressionPreset) { _, _ in
            if let currentPreviewID = viewModel.compressionPreview?.assetID {
                Task { await viewModel.previewCompression(for: currentPreviewID) }
            }
        }
        .alert("Xác nhận nén & thay thế an toàn", isPresented: $showCompressConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Bắt đầu nén", role: .destructive) {
                viewModel.startCompression()
            }
        } message: {
            Text(confirmAlertMessage(savings: savings))
        }
    }

    private func confirmAlertMessage(savings: (originalBytes: Int64, estimatedBytes: Int64, savedBytes: Int64)) -> String {
        let livePhotoClause = viewModel.skipLivePhotosInCompression
            ? " Các ảnh Live Photo sẽ được tự động giữ nguyên."
            : ""
        return "Nén \(viewModel.selectedCompressionIDs.count) mục bằng mức \"\(presetLabel(viewModel.compressionPreset))\" (ước tính tiết kiệm ~\(Formatters.fileSize(savings.savedBytes))).\n\nBản nén mới giữ nguyên ngày chụp, vị trí GPS, yêu thích và các album cũ. Bản gốc được chuyển an toàn vào \"Đã xóa gần đây\" (giữ 30 ngày). Tệp tiết kiệm dưới 15% sẽ tự động bỏ qua.\(livePhotoClause)"
    }

    // MARK: - Top Controls

    private var topControlsBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                // Filter pills
                HStack(spacing: 6) {
                    ForEach(CompressionFilter.allCases) { filter in
                        let isSelected = viewModel.compressionFilter == filter
                        let count = filterCount(for: filter)

                        Button {
                            viewModel.compressionFilter = filter
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: iconName(for: filter))
                                    .font(.caption)
                                Text(filter.rawValue)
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
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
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
                }

                Spacer()

                if viewModel.isLoadingCompressionSizes {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Đang đo dung lượng chính xác...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle("Bỏ qua Live Photo", isOn: $viewModel.skipLivePhotosInCompression)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    .disabled(viewModel.isCompressing)
                    .help("Mặc định BẬT để bảo vệ đoạn chuyển động 1.5 giây của Live Photo. Tắt tùy chọn này nếu bạn muốn nén Live Photo thành ảnh tĩnh HEIC.")
            }

            HStack(spacing: 12) {
                Text("Mức nén:")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Picker("Mức nén", selection: $viewModel.compressionPreset) {
                    ForEach(CompressionPreset.allCases) { preset in
                        Text(presetLabel(preset)).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(minWidth: 360, maxWidth: 440)
                .disabled(viewModel.isCompressing)

                Text(viewModel.compressionPreset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(.background)
    }

    // MARK: - Live Progress & Result Banners

    private func compressionProgressBanner(_ progress: CompressionBatchProgress) -> some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(progress.phase.isEmpty ? "Đang nén..." : progress.phase)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text("\(progress.completed) / \(progress.total) (\(Int((progress.fraction * 100).rounded()))%)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: progress.fraction)
                    .progressViewStyle(.linear)
            }

            Button {
                viewModel.cancelCompression()
            } label: {
                Label("Dừng", systemImage: "stop.fill")
                    .font(.callout.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.08))
    }

    private func lastResultBanner(_ result: CompressionBatchResult) -> some View {
        HStack(spacing: 10) {
            Image(systemName: result.compressedCount > 0 ? "checkmark.circle.fill" : "info.circle.fill")
                .foregroundStyle(result.compressedCount > 0 ? .green : .secondary)

            Text(
                "Lần nén gần nhất: \(result.compressedCount) tệp đã nén · Giảm \(Formatters.fileSize(result.savedBytes))"
                    + (result.skippedLivePhotos > 0 ? " · Bỏ qua \(result.skippedLivePhotos) Live Photo" : "")
                    + (result.skippedMinimalSavings > 0 ? " · Bỏ qua \(result.skippedMinimalSavings) đã tối ưu" : "")
                    + (result.failedCount > 0 ? " · \(result.failedCount) lỗi" : "")
            )
            .font(.caption.weight(.medium))

            Spacer()

            Button {
                viewModel.lastCompressionResult = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.bold())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Color.green.opacity(0.08))
    }

    // MARK: - Interactive Before/After Preview Strip

    private var beforeAfterPreviewStrip: some View {
        HStack(spacing: 16) {
            if viewModel.isLoadingCompressionPreview {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Đang nén thử để so sánh chất lượng gốc và sau nén...")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 150)
            } else if let preview = viewModel.compressionPreview {
                let compressedNSImage = preview.previewImageData.flatMap { NSImage(data: $0) }

                // Interactive comparison canvas
                if let originalImg = viewModel.compressionPreviewOriginalImage,
                   let compressedImg = compressedNSImage {
                    VStack(spacing: 6) {
                        beforeAfterVisualBox(original: originalImg, compressed: compressedImg)
                            .frame(width: 280, height: 175)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                            )

                        Picker("Chế độ xem trước", selection: $previewCompareMode) {
                            ForEach(PreviewCompareMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 260)
                    }
                } else if let originalImg = viewModel.compressionPreviewOriginalImage {
                    Image(nsImage: originalImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 240, height: 165)
                        .background(Color.black.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                // Exact savings readout
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Xem trước kết quả nén (\(presetLabel(viewModel.compressionPreset)))", systemImage: "slider.horizontal.below.square.filled.and.square")
                            .font(.headline)
                        Spacer()
                        Button {
                            viewModel.clearCompressionPreview()
                        } label: {
                            Label("Đóng xem trước", systemImage: "xmark")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack(spacing: 14) {
                        statPill(label: "Dung lượng gốc", value: Formatters.fileSize(preview.originalBytes), tint: .secondary)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        statPill(
                            label: preview.isEstimated ? "Ước tính sau nén" : "Thực tế sau nén",
                            value: Formatters.fileSize(preview.compressedBytes),
                            tint: preview.skippedTooSmall ? .orange : .green
                        )

                        let pct = Int(preview.savingsPercent.rounded())
                        Text(preview.skippedTooSmall ? "Chỉ giảm \(max(0, pct))%" : "Giảm \(max(0, pct))%")
                            .font(.callout.bold().monospacedDigit())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                (preview.skippedTooSmall ? Color.orange : Color.green).opacity(0.18),
                                in: Capsule()
                            )
                            .foregroundStyle(preview.skippedTooSmall ? .orange : .green)
                    }

                    if preview.skippedTooSmall {
                        Label(
                            "Ảnh đã tối ưu sẵn (< 15%), sẽ tự bỏ qua để không làm giảm chất lượng vô ích.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.orange)
                    } else if preview.isEstimated {
                        Text("Video sử dụng mức nén HEVC phần cứng — dung lượng trên là ước tính; bản thực tế sẽ tự kiểm tra ngưỡng ≥ 15% trước khi thay thế.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Kéo thanh trượt trên ảnh hoặc chuyển giữa \"Bản gốc\" / \"Sau nén\" để kiểm tra độ sắc nét trước khi nén hàng loạt.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func beforeAfterVisualBox(original: NSImage, compressed: NSImage) -> some View {
        switch previewCompareMode {
        case .original:
            ZStack(alignment: .topLeading) {
                Color.black
                Image(nsImage: original)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                previewCornerBadge("Bản gốc")
                    .padding(6)
            }
        case .compressed:
            ZStack(alignment: .topTrailing) {
                Color.black
                Image(nsImage: compressed)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                previewCornerBadge("Sau nén")
                    .padding(6)
            }
        case .split:
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let height = max(1, geo.size.height)
                let dividerX = width * splitRatio

                ZStack {
                    Color.black

                    Image(nsImage: compressed)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width, height: height)
                        .clipped()

                    Image(nsImage: original)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width, height: height)
                        .clipped()
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: dividerX, height: height)
                        }

                    // Vertical split handle
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: height)
                        .position(x: dividerX, y: height / 2)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 22, height: 22)
                        .overlay(
                            Image(systemName: "arrow.left.and.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.black)
                        )
                        .position(x: dividerX, y: height / 2)

                    VStack {
                        HStack {
                            previewCornerBadge("Gốc")
                            Spacer()
                            previewCornerBadge("Sau nén")
                        }
                        .padding(6)
                        Spacer()
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            splitRatio = min(0.92, max(0.08, value.location.x / width))
                        }
                )
            }
        }
    }

    private func previewCornerBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.72), in: Capsule())
            .foregroundStyle(.white)
    }

    private func statPill(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.bold().monospacedDigit())
                .foregroundStyle(tint == .secondary ? .primary : tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Bottom Action Bar

    private func bottomActionBar(
        candidatesCount: Int,
        savings: (originalBytes: Int64, estimatedBytes: Int64, savedBytes: Int64)
    ) -> some View {
        HStack(spacing: 10) {
            if viewModel.selectedCompressionIDs.isEmpty {
                Text("Chưa chọn mục nào · \(candidatesCount) tệp có thể nén")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    Text("Đã chọn \(viewModel.selectedCompressionIDs.count) mục")
                        .font(.callout.weight(.semibold).monospacedDigit())
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text("Ước tính giảm ~\(Formatters.fileSize(savings.savedBytes))")
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.green)
                }
            }

            Divider()
                .frame(height: 18)

            Button("Chọn top 20 nặng nhất") {
                viewModel.selectTopHeaviestCompressionCandidates(20)
            }
            .buttonStyle(.bordered)
            .disabled(candidatesCount == 0 || viewModel.isCompressing || viewModel.isPerformingAction)

            Button("Bỏ chọn") {
                viewModel.clearCompressionSelection()
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.selectedCompressionIDs.isEmpty || viewModel.isCompressing)

            Spacer()

            if viewModel.isCompressing {
                Button {
                    viewModel.cancelCompression()
                } label: {
                    Label("Dừng", systemImage: "stop.fill")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
            } else {
                Button {
                    showCompressConfirm = true
                } label: {
                    Label("Nén & Thay thế an toàn", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.selectedCompressionIDs.isEmpty || viewModel.isPerformingAction)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 46))
                .foregroundStyle(.secondary)
            Text("Chưa có tệp nặng cần nén trong bộ lọc này")
                .font(.title3.weight(.semibold))
            Text("Ứng dụng tự chọn các video và ảnh độ phân giải cao (≥ 1.5 MB hoặc ≥ 4 MP) để giúp bạn tiết kiệm nhiều dung lượng nhất mà vẫn giữ nguyên kỷ niệm.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            if viewModel.compressionFilter != .all {
                Button("Xem tất cả (\(viewModel.compressionCandidates.count))") {
                    viewModel.compressionFilter = .all
                }
                .buttonStyle(.bordered)
            } else if !viewModel.hasScannedOnce && !viewModel.isScanning {
                Button("Quét thư viện ngay") {
                    viewModel.startScan()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func presetLabel(_ preset: CompressionPreset) -> String {
        switch preset {
        case .gentle:
            return "Nhẹ nhàng"
        case .balanced:
            return "Cân bằng (Khuyên dùng)"
        case .compact:
            return "Siêu nhẹ"
        }
    }

    private func iconName(for filter: CompressionFilter) -> String {
        switch filter {
        case .all: return "square.grid.2x2"
        case .videos: return "video.fill"
        case .photos: return "photo.fill"
        }
    }

    private func filterCount(for filter: CompressionFilter) -> Int {
        switch filter {
        case .all:
            return viewModel.compressionCandidates.count
        case .videos:
            return viewModel.compressionCandidates.filter(\.isVideo).count
        case .photos:
            return viewModel.compressionCandidates.filter { !$0.isVideo }.count
        }
    }
}

// MARK: - Isolated Equatable Compression Candidate Cell (Zero Shadow, 240x240 Thumb)

private struct CompressionCandidateCell: View, Equatable {
    let item: PhotoItem
    let originalBytes: Int64
    let estimatedBytes: Int64
    let isSelected: Bool
    let isSkippedLivePhoto: Bool
    let isPreviewing: Bool
    let viewModel: AppViewModel

    nonisolated static func == (lhs: CompressionCandidateCell, rhs: CompressionCandidateCell) -> Bool {
        lhs.item == rhs.item
            && lhs.originalBytes == rhs.originalBytes
            && lhs.estimatedBytes == rhs.estimatedBytes
            && lhs.isSelected == rhs.isSelected
            && lhs.isSkippedLivePhoto == rhs.isSkippedLivePhoto
            && lhs.isPreviewing == rhs.isPreviewing
    }

    private var savingsPercent: Int {
        guard originalBytes > 0, estimatedBytes < originalBytes else { return 0 }
        let ratio = Double(originalBytes - estimatedBytes) / Double(originalBytes)
        return max(0, min(99, Int((ratio * 100).rounded())))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: item.id,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 155)
                .frame(maxWidth: .infinity)
                .clipped()
                .opacity(isSkippedLivePhoto ? 0.62 : 1.0)

                // Top overlays: checkbox + Live Photo / Video badges
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.white.opacity(0.9))
                        .padding(3)
                        .background(isSelected ? Color.white : Color.black.opacity(0.45), in: Circle())

                    Spacer()

                    if item.isLivePhoto {
                        Text(isSkippedLivePhoto ? "LIVE · Bỏ qua" : "LIVE")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background((isSkippedLivePhoto ? Color.orange : Color.yellow).opacity(0.9), in: Capsule())
                            .foregroundStyle(.black)
                    } else if item.isVideo {
                        Label(Formatters.duration(item.duration), systemImage: "video.fill")
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.9), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                .padding(8)

                // Bottom-right "Xem trước" button on photos
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        if !item.isVideo {
                            Button {
                                Task { await viewModel.previewCompression(for: item.id) }
                            } label: {
                                Label("Xem trước", systemImage: "eye.fill")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        isPreviewing ? Color.accentColor : Color.black.opacity(0.72),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .help("Nén thử ảnh này để so sánh chất lượng gốc và sau nén")
                        }
                    }
                    .padding(8)
                }
            }

            // Exact original size + estimated post-compression savings
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(Formatters.fileSize(originalBytes))
                        .font(.caption.bold().monospacedDigit())
                    Spacer()
                    Text(Formatters.dateTime(item.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if isSkippedLivePhoto {
                    Text("Giữ nguyên Live Photo (đang bật bảo vệ)")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text("~\(Formatters.fileSize(estimatedBytes)) · -\(savingsPercent)%")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isPreviewing ? Color.purple : (isSelected ? Color.accentColor : Color.secondary.opacity(0.22)),
                    lineWidth: (isSelected || isPreviewing) ? 2.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            viewModel.previewPhoto = item
        }
        .onTapGesture(count: 1) {
            viewModel.toggleCompressionSelection(item.id)
        }
    }
}
