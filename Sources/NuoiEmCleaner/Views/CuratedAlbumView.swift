import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

public struct CuratedAlbumView: View {
    @Bindable public var viewModel: AppViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 185, maximum: 220), spacing: 12)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let exportResult = viewModel.lastExportResult {
                exportSuccessBanner(exportResult)
                Divider()
            }

            if viewModel.isLoadingCurated && viewModel.curatedPhotos.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    ProgressView()
                    Text("Đang tải album \"\(AppViewModel.curatedAlbumTitle)\"...")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.curatedPhotos.isEmpty {
                emptyCuratedState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(viewModel.curatedPhotos) { photo in
                            CuratedTileView(
                                photo: photo,
                                isBusy: viewModel.isPerformingAction,
                                viewModel: viewModel,
                                onRemove: {
                                    Task { await viewModel.toggleCurated(photoID: photo.id) }
                                },
                                onPreview: {
                                    viewModel.previewPhoto = photo
                                },
                                onSearchSimilar: {
                                    Task { await viewModel.searchSimilar(toAssetID: photo.id) }
                                }
                            )
                        }
                    }
                    .padding(14)
                }
            }
        }
        .task {
            await viewModel.refreshCuratedAlbum()
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "heart.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.pink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Album \"\(AppViewModel.curatedAlbumTitle)\"")
                        .font(.headline)
                    Text(
                        "\(viewModel.curatedPhotos.count) ảnh đã chọn · Tổng dung lượng ~\(Formatters.fileSize(viewModel.totalCuratedBytes))"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                Task { await viewModel.refreshCuratedAlbum() }
            } label: {
                Label("Làm mới", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isLoadingCurated || viewModel.isExporting)

            Button {
                let target = viewModel.defaultExportDirectoryURL()
                Task { await viewModel.exportCuratedPhotos(to: target) }
            } label: {
                Label("Xuất nhanh (Exports/QuaTangEm)", systemImage: "bolt.circle")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.curatedPhotos.isEmpty || viewModel.isExporting)

            Button {
                chooseFolderAndExport()
            } label: {
                if viewModel.isExporting {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Đang xuất ảnh...")
                    }
                } else {
                    Label("Xuất ra thư mục (làm Video & Website)", systemImage: "square.and.arrow.up.fill")
                        .font(.callout.weight(.semibold))
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.pink)
            .controlSize(.large)
            .disabled(viewModel.curatedPhotos.isEmpty || viewModel.isExporting)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.background)
    }

    // MARK: - Export Banner

    private func exportSuccessBanner(_ summary: ExportSummary) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text("Đã xuất thành công \(summary.exportedCount) ảnh độ phân giải gốc vào:")
                .font(.callout.weight(.medium))
            Text(summary.directoryURL.path)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Mở trong Finder") {
                NSWorkspace.shared.open(summary.directoryURL)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.08))
    }

    // MARK: - Empty State

    private var emptyCuratedState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "heart.text.square")
                .font(.system(size: 52))
                .foregroundStyle(.pink.opacity(0.8))
            Text("Chưa có ảnh nào trong album \"\(AppViewModel.curatedAlbumTitle)\"")
                .font(.title3.weight(.semibold))
            Text("Trong tab Thư viện hoặc Ảnh tương tự, nhấn phím H hoặc bấm nút ❤️ QuaTangEm trên các tấm ảnh đẹp nhất để gom sẵn cho Video & Website kỷ niệm.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            Button("Chuyển sang Ảnh tương tự") {
                viewModel.selectedTab = .similar
            }
            .buttonStyle(.borderedProminent)
            .tint(.pink)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Folder Picker

    private func chooseFolderAndExport() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục xuất ảnh QuaTangEm"
        panel.message = "Ảnh độ phân giải gốc từ album QuaTangEm sẽ được xuất vào thư mục này để làm Video & Website."
        panel.prompt = "Xuất vào đây"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        let defaultDir = viewModel.defaultExportDirectoryURL()
        try? FileManager.default.createDirectory(at: defaultDir, withIntermediateDirectories: true)
        panel.directoryURL = defaultDir

        if panel.runModal() == .OK, let selectedURL = panel.url {
            Task { await viewModel.exportCuratedPhotos(to: selectedURL) }
        }
    }
}

// MARK: - Isolated Equatable Curated Tile (Anti-Lag: No shadows, 240x240 thumbs)

private struct CuratedTileView: View, Equatable {
    let photo: PhotoItem
    let isBusy: Bool
    let viewModel: AppViewModel
    let onRemove: () -> Void
    let onPreview: () -> Void
    let onSearchSimilar: () -> Void

    nonisolated static func == (lhs: CuratedTileView, rhs: CuratedTileView) -> Bool {
        lhs.photo == rhs.photo && lhs.isBusy == rhs.isBusy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                PhotoThumbnailView(
                    assetID: photo.id,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 175)
                .frame(maxWidth: .infinity)
                .clipped()

                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .padding(6)
                        .background(.black.opacity(0.68), in: Circle())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .padding(8)
                .help("Bỏ khỏi album QuaTangEm (không xóa khỏi Apple Photos)")
                .disabled(isBusy)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatters.dateTime(photo.creationDate))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Text("\(photo.pixelWidth)×\(photo.pixelHeight) · \(Formatters.fileSize(photo.estimatedFileSize))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onPreview) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Xem ảnh lớn")
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(Color.pink.opacity(0.28), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onPreview)
        .contextMenu {
            Button("Xem lớn", action: onPreview)
            if !photo.isVideo {
                Button("🔍 Tìm ảnh tương tự", action: onSearchSimilar)
            }
            Divider()
            Button("Bỏ khỏi album QuaTangEm", role: .destructive, action: onRemove)
        }
    }
}
