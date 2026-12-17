import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct ContentView: View {
    @Bindable public var viewModel: AppViewModel
    @State private var showClearCacheConfirm = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            if !viewModel.isAuthorized {
                permissionGateView
            } else {
                mainWorkspaceView
            }
        }
        .frame(minWidth: 1080, minHeight: 700)
        .task {
            await viewModel.onAppear()
        }
        .sheet(item: $viewModel.previewPhoto) { photo in
            PhotoLightboxSheet(photo: photo, viewModel: viewModel)
        }
        .sheet(item: $viewModel.previewComparisonGroup) { group in
            SimilarComparisonSheet(group: group, viewModel: viewModel)
        }
        .alert(
            "Đã xảy ra lỗi",
            isPresented: Binding(
                get: { viewModel.errorAlertMessage != nil },
                set: { if !$0 { viewModel.errorAlertMessage = nil } }
            )
        ) {
            Button("Đã hiểu", role: .cancel) {
                viewModel.errorAlertMessage = nil
            }
        } message: {
            Text(viewModel.errorAlertMessage ?? "")
        }
        .alert("Xóa bộ nhớ đệm?", isPresented: $showClearCacheConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa cache", role: .destructive) {
                Task { await viewModel.clearAnalysisCache() }
            }
        } message: {
            Text("Xóa bộ nhớ đệm? Lần quét tới sẽ phân tích lại ảnh từ đầu; không ảnh hưởng đến Apple Photos.")
        }
    }

    // MARK: - Permission Gate

    private var permissionGateView: some View {
        VStack(spacing: 18) {
            Spacer()

            VStack(spacing: 8) {
                Text("MacPhotosClean cần quyền truy cập Apple Photos")
                    .font(.title2.weight(.semibold))

                Text(permissionExplanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 500)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("• 100% xử lý offline trên máy bằng Apple Vision — không tải ảnh lên mạng.")
                Text("• Mọi thao tác xóa đều chuyển vào \"Đã xóa gần đây\" (30 ngày), có thể hoàn tác.")
                Text("• Duyệt thư viện theo Chủ đề & Người, tìm ảnh tương tự, nén tiết kiệm dung lượng và tạo video hành trình 1080p.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(16)
            .background(DesignTokens.panelBackground, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                    .stroke(DesignTokens.hairline, lineWidth: 1)
            )

            HStack(spacing: 10) {
                if viewModel.authStatus == .denied || viewModel.authStatus == .restricted {
                    Button("Mở Cài đặt Hệ thống") {
                        viewModel.openSystemSettingsPhotos()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Kiểm tra lại quyền") {
                        Task { await viewModel.refreshPermissionStatus() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button("Cấp quyền truy cập Ảnh") {
                        Task { await viewModel.requestPermission() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvasBackground)
    }

    private var permissionExplanation: String {
        switch viewModel.authStatus {
        case .denied:
            return "Quyền truy cập Thư viện Ảnh hiện đang bị tắt. Hãy mở Cài đặt Hệ thống → Quyền riêng tư & Bảo mật → Ảnh và bật cho MacPhotosClean."
        case .restricted:
            return "Quyền truy cập Thư viện Ảnh đang bị giới hạn bởi cài đặt hệ thống (Screen Time / MDM)."
        default:
            return "Ứng dụng cần quyền đọc và sắp xếp Thư viện Ảnh để dọn ảnh rác, gom ảnh tương tự, phân loại chủ đề/người và tạo video kỷ niệm."
        }
    }

    // MARK: - Main NavigationSplitView Sidebar Shell

    private var mainWorkspaceView: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebarView
                .navigationSplitViewColumnWidth(min: 210, ideal: 226, max: 256)
        } detail: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    compactTopBar
                    if viewModel.isScanning {
                        Divider()
                        scanProgressBar
                    }
                    Divider()

                    Group {
                        switch viewModel.selectedTab {
                        case .library:
                            LibraryBrowserView(viewModel: viewModel)
                        case .junk:
                            JunkCleanerView(viewModel: viewModel)
                        case .similar:
                            SimilarPickerView(viewModel: viewModel)
                        case .visualSearch:
                            VisualSearchView(viewModel: viewModel)
                        case .compression:
                            CompressionView(viewModel: viewModel)
                        case .storyPicker:
                            StoryPickerView(viewModel: viewModel)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()
                    safetyFooterBanner
                }

                if let toast = viewModel.toastMessage {
                    toastOverlay(toast)
                        .padding(.bottom, 38)
                        .transition(.opacity)
                }
            }
        }
        .onChange(of: viewModel.similarityPreset) { _, _ in
            viewModel.handleScanOptionChanged()
        }
        .onChange(of: viewModel.includeCrossDayDuplicates) { _, _ in
            viewModel.handleScanOptionChanged()
        }
        .onChange(of: viewModel.selectedScope) { _, _ in
            viewModel.persistScanPreferences()
        }
    }

    // MARK: - Quiet Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MacPhotosClean")
                    .font(.headline)
                Text("Apple Photos Offline AI")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(AppTab.allCases) { tab in
                        sidebarTabButton(tab)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }

            Spacer(minLength: 8)

            if viewModel.deletedCountThisSession > 0 || viewModel.freedBytesThisSession > 0 {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Phiên này")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if viewModel.deletedCountThisSession > 0 {
                        Text("Đã dọn: \(viewModel.deletedCountThisSession) ảnh")
                            .font(.caption)
                            .tabularDigits()
                    }
                    if viewModel.freedBytesThisSession > 0 {
                        Text("Tiết kiệm: ~\(Formatters.fileSize(viewModel.freedBytesThisSession))")
                            .font(.caption.weight(.medium))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.keep)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(DesignTokens.panelBackground, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                        .stroke(DesignTokens.hairline, lineWidth: 1)
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if viewModel.cacheStats.entryCount > 0 {
                    HStack(spacing: 6) {
                        Text("Cache: \(viewModel.cacheStats.entryCount) ảnh")
                            .font(.caption)
                            .tabularDigits()
                            .lineLimit(1)
                        Spacer()
                        Text(Formatters.fileSize(viewModel.cacheStats.databaseSizeBytes))
                            .font(.caption2)
                            .tabularDigits()
                            .foregroundStyle(.secondary)
                    }

                    Button("Xóa cache") {
                        showClearCacheConfirm = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(viewModel.isScanning || viewModel.isPerformingAction || viewModel.isCompressing)
                } else {
                    Text("Cache: trống")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let duration = viewModel.lastScanDuration, viewModel.hasScannedOnce && !viewModel.isScanning {
                    Text(String(format: "Quét gần nhất: %.1fs (%d ảnh)", duration, viewModel.totalScannedCount))
                        .font(.caption2)
                        .tabularDigits()
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(12)
        }
        .background(DesignTokens.elevatedBackground)
    }

    private func sidebarTabButton(_ tab: AppTab) -> some View {
        let isSelected = viewModel.selectedTab == tab
        let badge = badgeCount(for: tab)

        return Button {
            viewModel.selectedTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .regular))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)

                Text(tab.title)
                    .font(.callout.weight(isSelected ? .medium : .regular))
                    .lineLimit(1)

                Spacer()

                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.medium))
                        .tabularDigits()
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                isSelected ? DesignTokens.accent : Color.clear,
                in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
            )
            .foregroundStyle(isSelected ? .white : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func badgeCount(for tab: AppTab) -> Int {
        switch tab {
        case .library: return viewModel.allPhotos.count
        case .junk: return viewModel.junkItems.count + viewModel.emptyAlbums.count
        case .similar: return viewModel.similarGroups.count
        case .visualSearch: return viewModel.visualSearchMatches.count
        case .compression: return viewModel.compressionCandidates.count
        case .storyPicker: return viewModel.storyPickedPhotos.count
        }
    }

    // MARK: - Compact Single-Row Top Bar

    private var compactTopBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Text("Phạm vi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Phạm vi quét", selection: $viewModel.selectedScope) {
                    Text(ScopeOption.last30Days.label).tag(ScopeOption.last30Days)
                    Text(ScopeOption.last90Days.label).tag(ScopeOption.last90Days)
                    Text(ScopeOption.lastYear.label).tag(ScopeOption.lastYear)
                    Text(ScopeOption.allPhotos.label).tag(ScopeOption.allPhotos)

                    if !viewModel.albums.isEmpty {
                        Divider()
                        ForEach(viewModel.albums) { album in
                            Text("\(album.title) (\(album.count))")
                                .tag(ScopeOption.album(id: album.id, title: album.title))
                        }
                    }
                }
                .labelsHidden()
                .frame(width: 175)
                .disabled(viewModel.isScanning)
            }

            HStack(spacing: 5) {
                Text("Độ giống")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Độ nhạy ảnh tương tự", selection: $viewModel.similarityPreset) {
                    ForEach(SimilarityPreset.allCases) { preset in
                        Text(preset.shortLabel).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 185)
                .disabled(viewModel.isScanning)
                .help("Chặt (0.45): rất giống · Vừa (0.65): khuyên dùng · Rộng (0.85): cùng bối cảnh")
            }

            Toggle("Gom trùng khác ngày", isOn: $viewModel.includeCrossDayDuplicates)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(viewModel.isScanning)
                .help("Tìm cả ảnh trùng lặp lưu lại từ Zalo, Messenger hoặc tải về ở những ngày khác nhau.")

            Spacer()

            if viewModel.isScanning {
                Button("Dừng") {
                    viewModel.cancelScan()
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.destructive)
                .controlSize(.regular)
            } else {
                Button("Quét") {
                    viewModel.startScan()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(viewModel.isPerformingAction || viewModel.isCompressing)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Compact Live Scan Progress Bar

    private var scanProgressBar: some View {
        HStack(spacing: 10) {
            Text(viewModel.scanProgress.phase.isEmpty ? "Đang quét thư viện..." : viewModel.scanProgress.phase)
                .font(.caption.weight(.medium))
                .lineLimit(1)

            ProgressView(value: viewModel.scanProgress.fraction)
                .progressViewStyle(.linear)
                .frame(maxWidth: 240)

            Spacer()

            if viewModel.scanProgress.total > 0 {
                Text(
                    "\(viewModel.scanProgress.completed) / \(viewModel.scanProgress.total) (\(Int((viewModel.scanProgress.fraction * 100).rounded()))%)"
                )
                .font(.caption)
                .tabularDigits()
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 6)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Subtle Safety Footer Banner

    private var safetyFooterBanner: some View {
        HStack(spacing: 8) {
            Text("Mọi thao tác xóa đều chuyển vào Đã xóa gần đây (30 ngày) trong Apple Photos — an toàn, có thể hoàn tác.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if viewModel.authStatus == .limited {
                Text("Truy cập Ảnh giới hạn")
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.warning)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Quiet Toast Pill

    private func toastOverlay(_ toast: ToastMessage) -> some View {
        Text(toast.text)
            .font(.callout.weight(.medium))
            .foregroundStyle(toast.isError ? DesignTokens.destructive : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                    .stroke(toast.isError ? DesignTokens.destructive.opacity(0.45) : DesignTokens.hairline, lineWidth: 1)
            )
    }
}
