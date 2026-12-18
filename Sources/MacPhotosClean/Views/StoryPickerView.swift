import SwiftUI
@preconcurrency import AppKit
import UniformTypeIdentifiers
import MacPhotosCore

public struct StoryPickerView: View {
    @Bindable public var viewModel: AppViewModel

    private let targetCountOptions = [20, 30, 50, 80]
    private let secondsPerPhotoOptions: [Double] = [2.0, 3.0, 4.0]
    private let columns = [
        GridItem(.adaptive(minimum: 165, maximum: 195), spacing: DesignTokens.gridSpacing)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            autoPickControlPanel
                .coachmarkTarget(.storyAutoPickPanel)
            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            timelineHeaderBar
            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            if let exportResult = viewModel.lastExportResult {
                exportSuccessBanner(exportResult)
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
            }

            if let videoResult = viewModel.lastExportedVideoResult {
                videoSuccessBanner(videoResult)
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
            }

            if viewModel.storyPickedPhotos.isEmpty {
                emptyTimelineState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: DesignTokens.gridSpacing) {
                        ForEach(Array(viewModel.storyPickedPhotos.enumerated()), id: \.element.id) { index, photo in
                            StoryPickedTile(
                                index: index + 1,
                                photo: photo,
                                viewModel: viewModel
                            )
                            .equatable()
                        }
                    }
                    .padding(DesignTokens.barHorizontalPadding)
                }
                .background(DesignTokens.canvasBackground)
            }

            if viewModel.isExportingVideo, let progress = viewModel.videoExportProgress {
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)
                videoExportProgressBar(progress)
            }

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)
            bottomStudioBar
        }
        .background(DesignTokens.canvasBackground)
        .onAppear {
            if !viewModel.storyPickedPhotos.isEmpty {
                viewModel.prefetchThumbnails(
                    assetIDs: Array(viewModel.storyPickedPhotos.prefix(48).map(\.id)),
                    targetSize: DesignTokens.thumbnailTargetSize
                )
            }
        }
    }

    // MARK: - Top Auto-Pick Control Panel (Spacious 80x80 Face Cards + "Chọn People")

    private var autoPickControlPanel: some View {
        let clusters = viewModel.effectivePersonClusters

        return VStack(alignment: .leading, spacing: 10) {
            // People multi-select row
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(viewModel.t("Chọn người xuất hiện", "Select People"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DesignTokens.primaryText)
                    Text(
                        viewModel.storySelectedPersonIDs.isEmpty
                            ? viewModel.t("Để trống để lấy toàn thư viện", "Leave empty for entire library")
                            : viewModel.t(
                                "Đang chọn \(viewModel.storySelectedPersonIDs.count) người",
                                "\(viewModel.storySelectedPersonIDs.count) selected"
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()

                    Button {
                        viewModel.openPeopleStudio()
                    } label: {
                        Text(viewModel.t("Chọn People", "People Studio"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                            .foregroundStyle(Color.white)
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.t("Mở Studio Chọn People để gom & liên kết thêm khuôn mặt bị hụt", "Open People Studio to link and refine face groups"))
                }
                .frame(width: 175, alignment: .leading)

                if clusters.isEmpty {
                    Text("Chưa có cụm khuôn mặt — bấm \"Chọn People\" hoặc quét thư viện để nhận diện người offline.")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                    Spacer()
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(clusters) { cluster in
                                StoryPersonFaceCard(
                                    cluster: cluster,
                                    isSelected: viewModel.storySelectedPersonIDs.contains(cluster.id),
                                    viewModel: viewModel,
                                    onToggle: {
                                        viewModel.toggleStoryPersonSelection(cluster.id)
                                    }
                                )
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                if viewModel.storySelectedPersonIDs.count >= 2 {
                    Picker("Chế độ ghép người", selection: $viewModel.storyPeopleMatchMode) {
                        ForEach(PeopleMatchMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }
            }

            // Auto-pick parameters row (wraps cleanly at narrow widths)
            FlowLayout(spacing: 10, lineSpacing: 8) {
                HStack(spacing: 6) {
                    Text(viewModel.t("Số ảnh mục tiêu:", "Target count:"))
                        .font(.callout)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .noWrap()
                    Picker("Số ảnh mục tiêu", selection: $viewModel.storyTargetCount) {
                        ForEach(targetCountOptions, id: \.self) { count in
                            Text("\(count) ảnh").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 248)
                }

                Toggle(viewModel.t("Tránh nhắm mắt", "Avoid closed eyes"), isOn: $viewModel.storyExcludeClosedEyes)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    .noWrap()

                Toggle(viewModel.t("Kèm ảnh toàn thân/cảnh cùng chuyến đi", "Include same-trip scenic/full-body"), isOn: $viewModel.storyIncludeSameTripPhotos)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    .noWrap()
                    .help("Giữ lại cả ảnh chụp xa, chụp sau lưng hoặc toàn thân ở biển/du lịch trong cùng ngày đi chơi với người đã chọn")

                if !viewModel.storySelectedPersonIDs.isEmpty {
                    Button(viewModel.t("Bỏ chọn người", "Clear People")) {
                        viewModel.storySelectedPersonIDs.removeAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .noWrap()
                }

                Button {
                    viewModel.runStoryAutoPick()
                } label: {
                    Text(viewModel.t("Tự chọn ảnh đẹp", "Auto-Pick Best"))
                        .font(.callout.weight(.semibold))
                        .noWrap()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                .opacity((viewModel.allPhotos.isEmpty || viewModel.isScanning || viewModel.isExportingVideo) ? 0.45 : 1.0)
                .disabled(viewModel.allPhotos.isEmpty || viewModel.isScanning || viewModel.isExportingVideo)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 11)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Timeline Header Bar

    private var timelineHeaderBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Đã chọn \(viewModel.storyPickedPhotos.count) ảnh · \(viewModel.storyOrderMode.rawValue)")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .tabularDigits()
                    .noWrap()

                if !viewModel.storyPickedPhotos.isEmpty {
                    Text(
                        "· ~\(Formatters.fileSize(viewModel.totalStoryPickedBytes)) · Video ~\(Formatters.duration(viewModel.estimatedStoryVideoDurationSeconds))"
                    )
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
                    .noWrap()
                }

                Spacer(minLength: 8)
            }

            FlowLayout(spacing: 8, lineSpacing: 8) {
                Picker(
                    "Thứ tự ảnh",
                    selection: Binding(
                        get: { viewModel.storyOrderMode },
                        set: { viewModel.applyStoryOrder($0) }
                    )
                ) {
                    ForEach(StoryOrderMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 118)
                .disabled(viewModel.storyPickedPhotos.count < 2 || viewModel.isExportingVideo)

                Button(viewModel.t("Xáo trộn", "Shuffle")) {
                    viewModel.shuffleStoryPickedPhotos()
                }
                .buttonStyle(.bordered)
                .noWrap()
                .disabled(viewModel.storyPickedPhotos.count < 2 || viewModel.isExportingVideo)
                .help(viewModel.t("Xáo trộn ngẫu nhiên thứ tự ảnh (áp dụng cho cả xuất thư mục và video 1080p)", "Shuffle photo order for folder export and 1080p video"))

                HStack(spacing: 6) {
                    Text(viewModel.t("Tên album Photos:", "Photos Album:"))
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .noWrap()
                    TextField("Best Moments", text: $viewModel.pickedAlbumName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                        .disabled(viewModel.isFolderScope)
                        .onSubmit {
                            viewModel.persistScanPreferences()
                        }
                }

                Button(
                    viewModel.isSyncingStoryAlbum
                        ? viewModel.t("Đang lưu...", "Saving...")
                        : viewModel.t("Lưu vào Album Photos", "Save to Photos Album")
                ) {
                    Task { await viewModel.syncStoryPickToPhotosAlbum() }
                }
                .buttonStyle(.bordered)
                .noWrap()
                .disabled(viewModel.isFolderScope || viewModel.storyPickedPhotos.isEmpty || viewModel.isSyncingStoryAlbum || viewModel.isPerformingAction)

                Button(viewModel.t("Xóa danh sách", "Clear List")) {
                    viewModel.clearStoryPick()
                }
                .buttonStyle(.bordered)
                .noWrap()
                .disabled(viewModel.storyPickedPhotos.isEmpty || viewModel.isExportingVideo)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, DesignTokens.barVerticalPadding)
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Export Feedback Banners

    private func exportSuccessBanner(_ summary: ExportSummary) -> some View {
        HStack(spacing: 10) {
            Text("Đã xuất \(summary.exportedCount) ảnh đánh số vào:")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DesignTokens.keep)
                .tabularDigits()
            Text(summary.directoryURL.path)
                .font(.caption.monospaced())
                .foregroundStyle(DesignTokens.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Mở trong Finder") {
                NSWorkspace.shared.open(summary.directoryURL)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button {
                viewModel.lastExportResult = nil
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

    private func videoSuccessBanner(_ result: VideoExportResult) -> some View {
        HStack(spacing: 10) {
            Text(
                "Đã tạo video 1080p: \(result.photoCount) ảnh · \(Formatters.duration(result.durationSeconds)) · \(Formatters.fileSize(result.fileSizeBytes))"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(DesignTokens.keep)
            .tabularDigits()
            Text(result.outputURL.lastPathComponent)
                .font(.caption.monospaced())
                .foregroundStyle(DesignTokens.secondaryText)
                .lineLimit(1)
            Spacer()
            Button("Hiện trong Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([result.outputURL])
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button {
                viewModel.lastExportedVideoResult = nil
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

    // MARK: - Live Video Progress Bar

    private func videoExportProgressBar(_ progress: VideoExportProgress) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(progress.phase.isEmpty ? "Đang kết xuất video 1080p..." : progress.phase)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(DesignTokens.primaryText)
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int((progress.fraction * 100).rounded()))%")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .tabularDigits()
                }
                ProgressView(value: progress.fraction)
                    .progressViewStyle(.linear)
            }

            Button("Dừng") {
                viewModel.cancelJourneyVideoExport()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.destructive)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 9)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Bottom Video & Export Studio Bar

    private var bottomStudioBar: some View {
        VStack(alignment: .leading, spacing: 9) {
            FlowLayout(spacing: 10, lineSpacing: 8) {
                HStack(spacing: 6) {
                    Text(viewModel.t("Thời lượng/ảnh:", "Sec/photo:"))
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .noWrap()
                    Picker("Thời lượng mỗi ảnh", selection: $viewModel.storyVideoSecondsPerPhoto) {
                        ForEach(secondsPerPhotoOptions, id: \.self) { sec in
                            Text("\(Int(sec))s").tag(sec)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 126)
                    .disabled(viewModel.isExportingVideo)
                }

                Toggle("Ken Burns", isOn: $viewModel.storyVideoEnableKenBurns)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .noWrap()
                    .disabled(viewModel.isExportingVideo)

                Toggle(viewModel.t("Hiện ngày chụp", "Show Date"), isOn: $viewModel.storyVideoShowDate)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .noWrap()
                    .disabled(viewModel.isExportingVideo)

                TextField(viewModel.t("Tiêu đề mở đầu (tùy chọn)", "Opening title (optional)"), text: $viewModel.storyVideoTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
                    .disabled(viewModel.isExportingVideo)

                HStack(spacing: 6) {
                    Button(viewModel.t("Chọn nhạc nền", "Background Music")) {
                        chooseBackgroundMusic()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .noWrap()
                    .disabled(viewModel.isExportingVideo)

                    if let musicURL = viewModel.storyVideoMusicURL {
                        HStack(spacing: 4) {
                            Text(musicURL.lastPathComponent)
                                .font(.caption)
                                .foregroundStyle(DesignTokens.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 130)
                            Button {
                                viewModel.storyVideoMusicURL = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .help("Bỏ nhạc nền")
                            .disabled(viewModel.isExportingVideo)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(DesignTokens.mutedTagBackground, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            FlowLayout(spacing: 10, lineSpacing: 8) {
                Button(
                    viewModel.isExportingNumberedPhotos
                        ? viewModel.t("Đang xuất thư mục...", "Exporting Folder...")
                        : viewModel.t("Xuất thư mục đánh số", "Export Numbered Folder")
                ) {
                    chooseFolderAndExportNumbered()
                }
                .buttonStyle(.bordered)
                .noWrap()
                .disabled(viewModel.storyPickedPhotos.isEmpty || viewModel.isExportingNumberedPhotos || viewModel.isExportingVideo)

                if viewModel.isExportingVideo {
                    Button(viewModel.t("Dừng", "Stop")) {
                        viewModel.cancelJourneyVideoExport()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.destructive)
                    .noWrap()
                } else {
                    Button {
                        chooseDestinationAndExportVideo()
                    } label: {
                        Text(viewModel.t("Tạo Video (.mp4 1080p)", "Create 1080p MP4 Video"))
                            .font(.callout.weight(.semibold))
                            .noWrap()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                            .foregroundStyle(Color.white)
                    }
                    .buttonStyle(.plain)
                    .opacity((viewModel.storyPickedPhotos.isEmpty || viewModel.isExportingNumberedPhotos) ? 0.45 : 1.0)
                    .disabled(viewModel.storyPickedPhotos.isEmpty || viewModel.isExportingNumberedPhotos)
                }

                Text(
                    viewModel.t(
                        "Xuất ảnh gốc đánh số theo thứ tự hoặc dựng video 1080p offline.",
                        "Export numbered originals or render an offline 1080p MP4 video."
                    )
                )
                .font(.caption)
                .foregroundStyle(DesignTokens.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Empty State

    private var emptyTimelineState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Chưa có ảnh nào trong danh sách câu chuyện")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignTokens.primaryText)
            Text("Chọn một hoặc nhiều khuôn mặt ở thanh trên rồi bấm \"Tự chọn ảnh đẹp\" để gom ảnh chụp chung trải đều theo thời gian, hoặc bấm \"Chọn People\" để liên kết đủ khuôn mặt trước.")
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)

            HStack(spacing: 10) {
                if !viewModel.allPhotos.isEmpty {
                    Button("Tự chọn ảnh đẹp") {
                        viewModel.runStoryAutoPick()
                    }
                    .buttonStyle(.borderedProminent)
                } else if !viewModel.isScanning {
                    Button("Quét thư viện") {
                        viewModel.startScan()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button("Mở Chọn People") {
                    viewModel.openPeopleStudio()
                }
                .buttonStyle(.bordered)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - File Panels

    private func chooseBackgroundMusic() {
        let panel = NSOpenPanel()
        panel.title = "Chọn nhạc nền cho video"
        panel.message = "Hỗ trợ các định dạng âm thanh MP3, M4A, WAV, AAC."
        panel.prompt = "Chọn nhạc"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        var allowed: [UTType] = [.mp3, .mpeg4Audio, .wav]
        if let aac = UTType(filenameExtension: "aac") {
            allowed.append(aac)
        }
        panel.allowedContentTypes = allowed

        if panel.runModal() == .OK, let url = panel.url {
            viewModel.storyVideoMusicURL = url
        }
    }

    private func chooseFolderAndExportNumbered() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục xuất ảnh đánh số"
        panel.message = "Các ảnh gốc sẽ được lưu theo thứ tự thời gian (001_yyyy-MM-dd.jpg...)."
        panel.prompt = "Xuất vào đây"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        let defaultDir = viewModel.defaultExportDirectoryURL()
        try? FileManager.default.createDirectory(at: defaultDir, withIntermediateDirectories: true)
        panel.directoryURL = defaultDir

        if panel.runModal() == .OK, let selectedURL = panel.url {
            Task { await viewModel.exportNumberedStoryPhotos(to: selectedURL) }
        }
    }

    private func chooseDestinationAndExportVideo() {
        let panel = NSSavePanel()
        panel.title = "Lưu Video hành trình 1080p"
        panel.message = "Video MP4 1080p sẽ được kết xuất offline trực tiếp trên máy."
        panel.prompt = "Tạo Video"
        panel.nameFieldStringValue = "MemoryJourney.mp4"
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canCreateDirectories = true

        let defaultDir = viewModel.defaultExportDirectoryURL()
        try? FileManager.default.createDirectory(at: defaultDir, withIntermediateDirectories: true)
        panel.directoryURL = defaultDir

        if panel.runModal() == .OK, let url = panel.url {
            viewModel.startJourneyVideoExport(to: url)
        }
    }
}

// MARK: - Spacious 80x80 Story Multi-Select Person Face Card

private struct StoryPersonFaceCard: View {
    let cluster: PersonCluster
    let isSelected: Bool
    let viewModel: AppViewModel
    let onToggle: () -> Void

    @State private var faceImage: NSImage?
    private let thumbSize = CGSize(width: 220, height: 220)

    var body: some View {
        let displayImage = faceImage ?? viewModel.cachedFaceThumbnail(
            for: cluster.representativeAssetID,
            faceBox: cluster.representativeFaceBox,
            targetSize: thumbSize
        )

        Button(action: onToggle) {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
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
                            .stroke(isSelected ? DesignTokens.accent : DesignTokens.hairline, lineWidth: isSelected ? 2.2 : 1)
                    )

                    if isSelected {
                        Circle()
                            .fill(DesignTokens.accent)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            )
                            .padding(4)
                    }
                }

                Text(cluster.displayName)
                    .font(.caption.weight(isSelected ? .bold : .semibold))
                    .foregroundStyle(isSelected ? DesignTokens.accent : DesignTokens.primaryText)
                    .lineLimit(1)
                Text("\(cluster.photoCount) ảnh")
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
            }
            .frame(width: 88)
        }
        .buttonStyle(.plain)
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
}

// MARK: - Isolated Equatable Story Picked Tile (Zero Shadow, 240x240 Thumb)

private struct StoryPickedTile: View, Equatable {
    let index: Int
    let photo: PhotoItem
    let viewModel: AppViewModel

    nonisolated static func == (lhs: StoryPickedTile, rhs: StoryPickedTile) -> Bool {
        lhs.index == rhs.index && lhs.photo == rhs.photo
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
                .frame(height: 158)
                .frame(maxWidth: .infinity)
                .clipped()

                HStack(alignment: .top) {
                    Text(String(format: "#%02d", index))
                        .font(.caption2.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)

                    Spacer()

                    Button {
                        viewModel.removeFromStoryPick(photoID: photo.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .padding(5)
                            .background(.black.opacity(0.72), in: Circle())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .help("Bỏ khỏi danh sách")
                }
                .padding(7)
            }

            HStack(spacing: 4) {
                Text(Formatters.dateOnly(photo.creationDate))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(DesignTokens.primaryText)
                    .lineLimit(1)
                    .tabularDigits()

                Spacer(minLength: 4)

                if photo.qualityScore > 0 {
                    Text("\(Int((photo.qualityScore * 100).rounded()))%")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .tabularDigits()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(DesignTokens.cardSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(DesignTokens.hairline, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .instantClick(
            restoreSelectionOnDoubleClick: false,
            onSingleClick: {},
            onDoubleClick: {
                viewModel.previewPhoto = photo
            }
        )
        .contextMenu {
            Button("Xem lớn") {
                viewModel.previewPhoto = photo
            }
            Button("Tìm ảnh tương tự") {
                Task { await viewModel.searchSimilar(toAssetID: photo.id) }
            }
            Divider()
            Button("Bỏ khỏi danh sách", role: .destructive) {
                viewModel.removeFromStoryPick(photoID: photo.id)
            }
        }
    }
}
