import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct CompressionView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var showCompressConfirm = false
    @State private var showConvertLiveConfirm = false

    private let columns = [
        GridItem(.adaptive(minimum: 185, maximum: 220), spacing: DesignTokens.gridSpacing)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let candidates = viewModel.filteredCompressionCandidates
        let savings = viewModel.estimatedTotalCompressionSavings()

        VStack(spacing: 0) {
            topControlsBar
                .coachmarkTarget(.compressionControls)

            if viewModel.isFolderScope {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(DesignTokens.warning)
                    Text(
                        viewModel.t(
                            "Chế độ thư mục ngoài: tính năng nén & xem trước hiện chỉ áp dụng cho Thư viện Apple Photos.",
                            "External folder mode: compression and preview are currently only available for Apple Photos library items."
                        )
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, DesignTokens.barHorizontalPadding)
                .padding(.vertical, 7)
                .background(DesignTokens.warning.opacity(0.08))
            }

            if viewModel.isCompressing, let progress = viewModel.compressionProgress {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                compressionProgressBanner(progress)
            } else if let result = viewModel.lastCompressionResult {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                lastResultBanner(result)
            }

            if viewModel.isLoadingCompressionPreview || viewModel.compressionPreview != nil {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                beforeAfterPreviewStrip
            }

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            if candidates.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: DesignTokens.gridSpacing) {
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
                    .padding(DesignTokens.barHorizontalPadding)
                }
                .background(DesignTokens.canvasBackground)
            }

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)
            bottomActionBar(candidatesCount: candidates.count, savings: savings)
        }
        .background(DesignTokens.canvasBackground)
        .task {
            await viewModel.loadCompressionCandidatesIfNeeded()
        }
        .onChange(of: viewModel.compressionPreset) { _, _ in
            if let currentPreviewID = viewModel.compressionPreview?.assetID {
                Task { await viewModel.previewCompression(for: currentPreviewID) }
            }
        }
        .alert(viewModel.t("Xác nhận nén & thay thế an toàn", "Confirm Safe Compress & Replace"), isPresented: $showCompressConfirm) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(viewModel.t("Bắt đầu nén", "Start Compression"), role: .destructive) {
                viewModel.startCompression()
            }
        } message: {
            Text(confirmAlertMessage(savings: savings))
        }
        .alert(
            viewModel.t("Chuyển Live Photo sang ảnh tĩnh HEIC?", "Convert Live Photos to Static HEIC?"),
            isPresented: $showConvertLiveConfirm
        ) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(viewModel.t("Chuyển \(viewModel.selectedLivePhotoCount) Live Photo", "Convert \(viewModel.selectedLivePhotoCount) Live Photos"), role: .destructive) {
                Task { await viewModel.convertSelectedLivePhotosToStatic() }
            }
        } message: {
            Text(
                viewModel.t(
                    "Chuyển \(viewModel.selectedLivePhotoCount) Live Photo đã chọn sang ảnh tĩnh HEIC (loại bỏ clip .mov kèm theo để giảm 2–4× dung lượng). Bản nén giữ nguyên ngày chụp, GPS, yêu thích và album. Bản Live Photo gốc được giữ an toàn trong \"Đã xóa gần đây\" suốt 30 ngày.",
                    "Convert \(viewModel.selectedLivePhotoCount) selected Live Photos to static HEIC (removes bundled .mov clip for 2–4× smaller files). Metadata, favorites, and albums are preserved; original Live Photos move safely to Recently Deleted for 30 days."
                )
            )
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
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(CompressionFilter.allCases) { filter in
                    QuietFilterChip(
                        title: filter.title(lang: viewModel.appLanguage),
                        count: viewModel.compressionCount(for: filter),
                        isSelected: viewModel.compressionFilter == filter
                    ) {
                        viewModel.compressionFilter = filter
                    }
                }

                if viewModel.isLoadingCompressionSizes {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text(viewModel.t("Đang đo dung lượng chính xác...", "Measuring exact sizes..."))
                            .font(.caption)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .noWrap()
                    }
                }

                Toggle(viewModel.t("Bỏ qua Live Photo", "Skip Live Photos"), isOn: $viewModel.skipLivePhotosInCompression)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    .noWrap()
                    .disabled(viewModel.isCompressing)
                    .help("Mặc định BẬT để bảo vệ đoạn chuyển động 1.5 giây của Live Photo. Tắt tùy chọn này nếu bạn muốn nén Live Photo thành ảnh tĩnh HEIC.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            FlowLayout(spacing: 10, lineSpacing: 6) {
                Text(viewModel.t("Mức nén:", "Preset:"))
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .noWrap()

                Picker("Mức nén", selection: $viewModel.compressionPreset) {
                    ForEach(CompressionPreset.allCases) { preset in
                        Text(presetLabel(preset)).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 390)
                .disabled(viewModel.isCompressing)

                Text(viewModel.compressionPreset.subtitle)
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Live Progress & Result Banners

    private func compressionProgressBanner(_ progress: CompressionBatchProgress) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(progress.phase.isEmpty ? "Đang nén..." : progress.phase)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(DesignTokens.primaryText)
                        .lineLimit(1)
                    Spacer()
                    Text("\(progress.completed) / \(progress.total) (\(Int((progress.fraction * 100).rounded()))%)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .tabularDigits()
                }

                ProgressView(value: progress.fraction)
                    .progressViewStyle(.linear)
            }

            Button("Dừng") {
                viewModel.cancelCompression()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.destructive)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 9)
        .background(DesignTokens.panelBackground)
    }

    private func lastResultBanner(_ result: CompressionBatchResult) -> some View {
        HStack(spacing: 10) {
            Text(
                "Lần nén gần nhất: \(result.compressedCount) tệp đã nén · Giảm \(Formatters.fileSize(result.savedBytes))"
                    + (result.skippedLivePhotos > 0 ? " · Bỏ qua \(result.skippedLivePhotos) Live Photo" : "")
                    + (result.skippedMinimalSavings > 0 ? " · Bỏ qua \(result.skippedMinimalSavings) đã tối ưu" : "")
                    + (result.failedCount > 0 ? " · \(result.failedCount) lỗi" : "")
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(result.compressedCount > 0 ? DesignTokens.keep : DesignTokens.secondaryText)
            .tabularDigits()

            Spacer()

            Button {
                viewModel.lastCompressionResult = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(DesignTokens.secondaryText)
            .help("Ẩn thông báo")
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 7)
        .background(DesignTokens.keep.opacity(0.10))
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
                        .foregroundStyle(DesignTokens.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: 150)
            } else if let preview = viewModel.compressionPreview {
                if let originalImg = viewModel.compressionPreviewOriginalImage,
                   let compressedImg = viewModel.compressionPreviewCompressedImage {
                    BeforeAfterComparisonBox(original: originalImg, compressed: compressedImg)
                } else if let originalImg = viewModel.compressionPreviewOriginalImage {
                    Image(nsImage: originalImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 240, height: 160)
                        .background(Color.black.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Xem trước kết quả nén (\(presetLabel(viewModel.compressionPreset)))")
                            .font(.headline)
                            .foregroundStyle(DesignTokens.primaryText)
                        Spacer()
                        Button("Đóng xem trước") {
                            viewModel.clearCompressionPreview()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack(spacing: 12) {
                        statBlock(label: "Dung lượng gốc", value: Formatters.fileSize(preview.originalBytes), tint: nil)
                        Text("→")
                            .foregroundStyle(DesignTokens.secondaryText)
                        statBlock(
                            label: preview.isEstimated ? "Ước tính sau nén" : "Thực tế sau nén",
                            value: Formatters.fileSize(preview.compressedBytes),
                            tint: preview.skippedTooSmall ? DesignTokens.warning : DesignTokens.keep
                        )

                        let pct = Int(preview.savingsPercent.rounded())
                        StudioBadge(
                            preview.skippedTooSmall ? "Chỉ giảm \(max(0, pct))%" : "Giảm \(max(0, pct))%",
                            tint: preview.skippedTooSmall ? DesignTokens.warning : DesignTokens.keep,
                            filled: true
                        )
                    }

                    if preview.skippedTooSmall {
                        Text("Ảnh đã tối ưu sẵn (< 15%), sẽ tự bỏ qua để không làm giảm chất lượng vô ích.")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(DesignTokens.warning)
                    } else if preview.isEstimated {
                        Text("Video sử dụng mức nén HEVC phần cứng — dung lượng trên là ước tính; bản thực tế sẽ tự kiểm tra ngưỡng ≥ 15% trước khi thay thế.")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.secondaryText)
                    } else {
                        Text("Kéo thanh trượt trên ảnh hoặc chuyển giữa \"Bản gốc\" và \"Sau nén\" để kiểm tra độ sắc nét trước khi nén hàng loạt.")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 12)
        .background(DesignTokens.panelBackground)
    }

    private func statBlock(label: String, value: String, tint: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(DesignTokens.secondaryText)
            Text(value)
                .font(.callout.weight(.semibold))
                .tabularDigits()
                .foregroundStyle(tint ?? DesignTokens.primaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                .stroke(DesignTokens.hairline, lineWidth: 1)
        )
    }

    // MARK: - Bottom Action Bar

    private func bottomActionBar(
        candidatesCount: Int,
        savings: (originalBytes: Int64, estimatedBytes: Int64, savedBytes: Int64)
    ) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            if viewModel.selectedCompressionIDs.isEmpty {
                Text(viewModel.t("Chưa chọn mục nào · \(candidatesCount) tệp có thể nén", "None selected · \(candidatesCount) candidates"))
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
                    .noWrap()
            } else {
                HStack(spacing: 6) {
                    Text(viewModel.t("Đã chọn \(viewModel.selectedCompressionIDs.count) mục", "\(viewModel.selectedCompressionIDs.count) selected"))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .tabularDigits()
                        .noWrap()
                    Text("·")
                        .foregroundStyle(DesignTokens.secondaryText)
                    Text(viewModel.t("Ước tính giảm ~\(Formatters.fileSize(savings.savedBytes))", "Est. save ~\(Formatters.fileSize(savings.savedBytes))"))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(DesignTokens.keep)
                        .tabularDigits()
                        .noWrap()
                }
            }

            Button(viewModel.t("Chọn top 20 nặng nhất", "Select Top 20 Largest")) {
                viewModel.selectTopHeaviestCompressionCandidates(20)
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(candidatesCount == 0 || viewModel.isCompressing || viewModel.isPerformingAction)

            Button(viewModel.t("Bỏ chọn", "Deselect")) {
                viewModel.clearCompressionSelection()
            }
            .buttonStyle(.bordered)
            .noWrap()
            .disabled(viewModel.selectedCompressionIDs.isEmpty || viewModel.isCompressing)

            if viewModel.isCompressing {
                Button(viewModel.t("Dừng", "Stop")) {
                    viewModel.cancelCompression()
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.destructive)
                .noWrap()
            } else {
                if !viewModel.isFolderScope && (viewModel.compressionFilter == .livePhotos || viewModel.selectedLivePhotoCount > 0) {
                    Button(
                        viewModel.t(
                            "Chuyển Live Photo → Ảnh tĩnh HEIC",
                            "Convert Live Photo → Static HEIC"
                        )
                    ) {
                        showConvertLiveConfirm = true
                    }
                    .buttonStyle(.bordered)
                    .noWrap()
                    .disabled(viewModel.selectedLivePhotoCount == 0 || viewModel.isPerformingAction)
                    .help(
                        viewModel.t(
                            "Loại bỏ đoạn video .mov 1.5s kèm theo để giảm 2–4× dung lượng (bản gốc vẫn ở Đã xóa gần đây 30 ngày)",
                            "Remove bundled 1.5s .mov clip for 2–4× savings (original stays in Recently Deleted for 30 days)"
                        )
                    )
                }

                Button {
                    showCompressConfirm = true
                } label: {
                    Text(viewModel.t("Nén & Thay thế an toàn", "Compress & Safe Replace"))
                        .font(.callout.weight(.semibold))
                        .noWrap()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                .opacity((viewModel.isFolderScope || viewModel.selectedCompressionIDs.isEmpty || viewModel.isPerformingAction) ? 0.45 : 1.0)
                .disabled(viewModel.isFolderScope || viewModel.selectedCompressionIDs.isEmpty || viewModel.isPerformingAction)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Chưa có tệp nặng cần nén trong bộ lọc này")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignTokens.primaryText)
            Text("Ứng dụng tự chọn các video và ảnh độ phân giải cao (≥ 1.5 MB hoặc ≥ 4 MP) để giúp bạn tiết kiệm dung lượng mà vẫn giữ nguyên kỷ niệm.")
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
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
}

// MARK: - Isolated Before/After Comparison Box (60-120fps Drag Isolation)

private struct BeforeAfterComparisonBox: View {
    let original: NSImage
    let compressed: NSImage

    private enum PreviewCompareMode: String, CaseIterable, Identifiable {
        case split = "Kéo so sánh"
        case original = "Bản gốc"
        case compressed = "Sau nén"

        var id: String { rawValue }
    }

    @State private var compareMode: PreviewCompareMode = .split
    @State private var splitRatio: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 6) {
            visualBox
                .frame(width: 280, height: 172)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                        .stroke(DesignTokens.hairline, lineWidth: 1)
                )

            Picker("Chế độ xem trước", selection: $compareMode) {
                ForEach(PreviewCompareMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
        }
    }

    @ViewBuilder
    private var visualBox: some View {
        switch compareMode {
        case .original:
            ZStack(alignment: .topLeading) {
                Color.black
                Image(nsImage: original)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                cornerBadge("Bản gốc")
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
                cornerBadge("Sau nén")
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

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: height)
                        .position(x: dividerX, y: height / 2)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Image(systemName: "arrow.left.and.right")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.black)
                        )
                        .position(x: dividerX, y: height / 2)

                    VStack {
                        HStack {
                            cornerBadge("Gốc")
                            Spacer()
                            cornerBadge("Sau nén")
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

    private func cornerBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
            .foregroundStyle(.white)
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
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 155)
                .frame(maxWidth: .infinity)
                .clipped()
                .opacity(isSkippedLivePhoto ? 0.60 : 1.0)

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

                    if item.isLivePhoto {
                        Text(isSkippedLivePhoto ? "LIVE · Bỏ qua" : "LIVE")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((isSkippedLivePhoto ? DesignTokens.warning : Color.black).opacity(0.88), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                            .foregroundStyle(.white)
                    } else if item.isVideo {
                        Text("Video \(Formatters.duration(item.duration))")
                            .font(.caption2.weight(.semibold))
                            .tabularDigits()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                            .foregroundStyle(.white)
                    }
                }
                .padding(7)

                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        if !item.isVideo && !viewModel.isFolderScope {
                            Button {
                                Task { await viewModel.previewCompression(for: item.id) }
                            } label: {
                                Text(viewModel.t("Xem trước", "Preview"))
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        isPreviewing ? DesignTokens.accent : Color.black.opacity(0.76),
                                        in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius)
                                    )
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.t("Nén thử ảnh này để so sánh chất lượng gốc và sau nén", "Preview compression quality before/after"))
                        }
                    }
                    .padding(7)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(Formatters.fileSize(originalBytes))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .tabularDigits()
                    Spacer()
                    Text(Formatters.dateOnly(item.creationDate))
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                        .tabularDigits()
                }

                if isSkippedLivePhoto {
                    Text("Giữ nguyên Live Photo")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DesignTokens.warning)
                        .lineLimit(1)
                } else {
                    Text("~\(Formatters.fileSize(estimatedBytes)) · -\(savingsPercent)%")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DesignTokens.keep)
                        .lineLimit(1)
                        .tabularDigits()
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(DesignTokens.cardSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(
                    isPreviewing ? DesignTokens.accentViolet : (isSelected ? DesignTokens.accent : DesignTokens.hairline),
                    lineWidth: (isSelected || isPreviewing) ? 2 : 1
                )
        )
        .contentShape(Rectangle())
        .instantClick(
            onSingleClick: {
                viewModel.toggleCompressionSelection(item.id)
            },
            onDoubleClick: {
                viewModel.previewPhoto = item
            }
        )
    }
}
