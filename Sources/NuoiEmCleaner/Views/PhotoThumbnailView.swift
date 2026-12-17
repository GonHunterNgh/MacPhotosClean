import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

public struct PhotoThumbnailView: View {
    public let assetID: String
    public let targetSize: CGSize
    public let contentMode: ContentMode
    public let viewModel: AppViewModel

    @State private var image: NSImage?
    @State private var didFinishLoading = false

    public init(
        assetID: String,
        targetSize: CGSize = CGSize(width: 240, height: 240),
        contentMode: ContentMode = .fill,
        viewModel: AppViewModel
    ) {
        self.assetID = assetID
        self.targetSize = targetSize
        self.contentMode = contentMode
        self.viewModel = viewModel
    }

    private var taskKey: String {
        "\(assetID)_\(Int(targetSize.width.rounded()))x\(Int(targetSize.height.rounded()))"
    }

    public var body: some View {
        let displayImage = image ?? viewModel.cachedThumbnail(for: assetID, targetSize: targetSize)

        ZStack {
            Color(nsColor: .controlBackgroundColor)

            if let displayImage {
                Image(nsImage: displayImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if didFinishLoading {
                Image(systemName: "photo")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
            } else {
                Color.secondary.opacity(0.08)
            }
        }
        .clipped()
        .task(id: taskKey) {
            if let cached = viewModel.cachedThumbnail(for: assetID, targetSize: targetSize) {
                self.image = cached
                self.didFinishLoading = true
                return
            }
            self.image = nil
            self.didFinishLoading = false
            let loaded = await viewModel.thumbnail(for: assetID, targetSize: targetSize)
            if !Task.isCancelled {
                self.image = loaded
                self.didFinishLoading = true
            }
        }
        .onDisappear {
            if image == nil {
                didFinishLoading = false
            }
        }
    }
}

// MARK: - Full-Resolution Lightbox Preview

public struct PhotoLightboxSheet: View {
    public let photo: PhotoItem
    public let viewModel: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var fullImage: NSImage?
    @State private var isLoading = true
    @State private var zoomScale: CGFloat = 1.0

    public init(photo: PhotoItem, viewModel: AppViewModel) {
        self.photo = photo
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(Formatters.dateTime(photo.creationDate))
                            .font(.headline)
                        if photo.isVideo {
                            Label("Video \(Formatters.duration(photo.duration))", systemImage: "video.fill")
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(.purple.opacity(0.18), in: Capsule())
                                .foregroundStyle(.purple)
                        }
                        if photo.isLivePhoto {
                            Label("Live Photo", systemImage: "livephoto")
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(.yellow.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                        if photo.isScreenshot {
                            Label("Ảnh chụp màn hình", systemImage: "camera.viewfinder")
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }

                    HStack(spacing: 12) {
                        if photo.pixelWidth > 0 && photo.pixelHeight > 0 {
                            Text("\(photo.pixelWidth) × \(photo.pixelHeight)")
                        }
                        Text(Formatters.fileSize(viewModel.exactFileSize(for: photo)))
                        if photo.qualityScore > 0 {
                            Text("Điểm chất lượng: \(Int((photo.qualityScore * 100).rounded()))%")
                        }
                        if photo.hasFaces {
                            Label("Có khuôn mặt", systemImage: "face.smiling")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if !photo.isVideo {
                    Button {
                        dismiss()
                        Task { await viewModel.searchSimilar(toAssetID: photo.id) }
                    } label: {
                        Label("Tìm ảnh tương tự", systemImage: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    Task { await viewModel.toggleCurated(photoID: photo.id) }
                } label: {
                    let inCurated = viewModel.isInCurated(photo.id)
                    Label(
                        inCurated ? "Đã trong QuaTangEm" : "Thêm vào QuaTangEm",
                        systemImage: inCurated ? "heart.fill" : "heart"
                    )
                }
                .tint(viewModel.isInCurated(photo.id) ? .pink : .secondary)
                .buttonStyle(.bordered)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        zoomScale = zoomScale > 1.0 ? 1.0 : 2.0
                    }
                } label: {
                    Label(zoomScale > 1.0 ? "Thu vừa" : "Phóng to 2x", systemImage: zoomScale > 1.0 ? "minus.magnifyingglass" : "plus.magnifyingglass")
                }
                .buttonStyle(.bordered)

                Button("Đóng") {
                    dismiss()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            // Image viewport
            GeometryReader { geo in
                ScrollView([.horizontal, .vertical]) {
                    ZStack {
                        Color.black.opacity(0.92)

                        if let fullImage {
                            Image(nsImage: fullImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(
                                    width: max(geo.size.width, geo.size.width * zoomScale),
                                    height: max(geo.size.height, geo.size.height * zoomScale)
                                )
                                .onTapGesture(count: 2) {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        zoomScale = zoomScale > 1.0 ? 1.0 : 2.0
                                    }
                                }
                        } else if isLoading {
                            VStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.large)
                                Text("Đang tải ảnh độ phân giải cao...")
                                    .font(.callout)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.largeTitle)
                                    .foregroundStyle(.white.opacity(0.7))
                                Text("Không thể tải ảnh độ phân giải cao")
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 860, idealWidth: 1060, minHeight: 620, idealHeight: 740)
        .task(id: photo.id) {
            isLoading = true
            fullImage = await viewModel.fullImage(for: photo.id, maxDimension: 2200)
            isLoading = false
        }
    }
}

// MARK: - Full-Resolution Side-by-Side Comparison Sheet

public struct SimilarComparisonSheet: View {
    public let group: SimilarGroup
    public let viewModel: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var loadedImages: [String: NSImage] = [:]

    public init(group: SimilarGroup, viewModel: AppViewModel) {
        self.group = group
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("So sánh độ phân giải cao (\(group.items.count) ảnh)")
                        .font(.headline)
                    Text("Bấm vào ảnh để chuyển trạng thái GIỮ / Sẽ xóa · Nhấn Esc để đóng")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Đóng") {
                    dismiss()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                        comparisonColumn(item: item, index: index)
                    }
                }
                .padding(16)
            }
            .background(Color.black.opacity(0.9))
        }
        .frame(minWidth: 980, idealWidth: 1180, minHeight: 660, idealHeight: 780)
        .task(id: group.id) {
            for item in group.items {
                if Task.isCancelled { break }
                if let img = await viewModel.fullImage(for: item.id, maxDimension: 1800) {
                    loadedImages[item.id] = img
                }
            }
        }
    }

    @ViewBuilder
    private func comparisonColumn(item: PhotoItem, index: Int) -> some View {
        let isKept = viewModel.isKept(item.id, in: group)
        let isRecommended = item.id == group.recommendedKeepID
        let inCurated = viewModel.isInCurated(item.id)

        VStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let img = loadedImages[item.id] {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        PhotoThumbnailView(
                            assetID: item.id,
                            targetSize: CGSize(width: 720, height: 720),
                            contentMode: .fit,
                            viewModel: viewModel
                        )
                    }
                }
                .frame(width: group.items.count <= 2 ? 540 : 420, height: 520)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .opacity(isKept ? 1.0 : 0.48)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isKept ? Color.green : Color.red.opacity(0.75), lineWidth: isKept ? 3 : 2)
                )

                HStack(spacing: 6) {
                    Text("#\(index + 1)")
                        .font(.caption.bold().monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())

                    Text(isKept ? "GIỮ" : "Sẽ xóa")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(isKept ? Color.green : Color.red, in: Capsule())
                        .foregroundStyle(.white)

                    if isRecommended {
                        Text("⭐ Đề xuất đẹp nhất")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.amberBadge, in: Capsule())
                            .foregroundStyle(.black)
                    }
                }
                .padding(10)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.toggleKeep(photoID: item.id, in: group)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(item.pixelWidth)×\(item.pixelHeight) · \(Formatters.fileSize(item.estimatedFileSize))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                    HStack(spacing: 8) {
                        Text("Điểm: \(Int((item.qualityScore * 100).rounded()))%")
                        if item.hasFaces {
                            Label("Có mặt", systemImage: "face.smiling")
                        }
                        Text(Formatters.timeOnly(item.creationDate))
                    }
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.65))
                }

                Spacer()

                Button {
                    Task { await viewModel.toggleCurated(photoID: item.id) }
                } label: {
                    Image(systemName: inCurated ? "heart.fill" : "heart")
                        .foregroundStyle(inCurated ? .pink : .white.opacity(0.85))
                }
                .buttonStyle(.bordered)
                .help(inCurated ? "Bỏ khỏi QuaTangEm" : "Thêm vào QuaTangEm")
            }
            .padding(.horizontal, 4)
        }
        .frame(width: group.items.count <= 2 ? 540 : 420)
    }
}

extension Color {
    static let amberBadge = Color(red: 1.0, green: 0.80, blue: 0.25)
}
