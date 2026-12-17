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
        .frame(minWidth: 1100, minHeight: 720)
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
        VStack(spacing: 20) {
            Spacer()

            if let appIcon = loadBrandIcon() {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            VStack(spacing: 8) {
                Text("MacPhotosClean cần quyền truy cập Apple Photos")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)

                Text(permissionExplanation)
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 500)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("• 100% xử lý offline trên máy bằng Apple Vision — không tải ảnh lên mạng.")
                Text("• Mọi thao tác xóa đều chuyển vào \"Đã xóa gần đây\" (30 ngày), có thể hoàn tác.")
                Text("• Duyệt thư viện theo Chủ đề & Người, liên kết khuôn mặt tương tác, nén tiết kiệm dung lượng và tạo video 1080p.")
            }
            .font(.callout)
            .foregroundStyle(DesignTokens.secondaryText)
            .padding(16)
            .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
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
                    .tint(DesignTokens.accent)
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
                    .tint(DesignTokens.accent)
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

    // MARK: - Main NavigationSplitView Studio Shell

    private var mainWorkspaceView: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebarView
                .navigationSplitViewColumnWidth(min: 224, ideal: 240, max: 268)
        } detail: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    compactTopBar
                    if viewModel.isScanning {
                        Rectangle()
                            .fill(DesignTokens.hairline)
                            .frame(height: 1)
                        scanProgressBar
                    }
                    Rectangle()
                        .fill(DesignTokens.hairline)
                        .frame(height: 1)

                    Group {
                        switch viewModel.selectedTab {
                        case .library:
                            LibraryBrowserView(viewModel: viewModel)
                        case .people:
                            PeopleLinkerView(viewModel: viewModel)
                        case .visualSearch:
                            VisualSearchView(viewModel: viewModel)
                        case .junk:
                            JunkCleanerView(viewModel: viewModel)
                        case .similar:
                            SimilarPickerView(viewModel: viewModel)
                        case .compression:
                            CompressionView(viewModel: viewModel)
                        case .storyPicker:
                            StoryPickerView(viewModel: viewModel)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Rectangle()
                        .fill(DesignTokens.hairline)
                        .frame(height: 1)
                    safetyFooterBanner
                }
                .background(DesignTokens.canvasBackground)

                if let toast = viewModel.toastMessage {
                    toastOverlay(toast)
                        .padding(.bottom, 40)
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

    // MARK: - High-Contrast Studio Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            // Top Brand Header with 28x28 rounded App Icon + Studio pill
            HStack(spacing: 10) {
                if let appIcon = loadBrandIcon() {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                } else {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(DesignTokens.accentGradient)
                        .frame(width: 28, height: 28)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("MacPhotosClean")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(DesignTokens.primaryText)
                            .lineLimit(1)

                        StudioBadge("Studio", tint: DesignTokens.accent)
                    }
                    Text("Apple Photos Offline AI")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DesignTokens.tertiaryText)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            // Grouped Navigation Sections
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    sidebarGroup(title: "Khám phá", tabs: [.library, .people, .visualSearch])
                    sidebarGroup(title: "Dọn dẹp", tabs: [.junk, .similar, .compression])
                    sidebarGroup(title: "Sáng tạo", tabs: [.storyPicker])
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }

            Spacer(minLength: 8)

            // Session Savings Card
            if viewModel.deletedCountThisSession > 0 || viewModel.freedBytesThisSession > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PHIÊN NÀY")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(DesignTokens.keep)
                    if viewModel.deletedCountThisSession > 0 {
                        Text("Đã dọn: \(viewModel.deletedCountThisSession) ảnh")
                            .font(.caption.weight(.medium))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.primaryText)
                    }
                    if viewModel.freedBytesThisSession > 0 {
                        Text("Tiết kiệm: ~\(Formatters.fileSize(viewModel.freedBytesThisSession))")
                            .font(.caption.weight(.semibold))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.keep)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                        .stroke(DesignTokens.keep.opacity(0.32), lineWidth: 1)
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            // Bottom Cache Status Card
            VStack(alignment: .leading, spacing: 7) {
                if viewModel.cacheStats.entryCount > 0 {
                    HStack(spacing: 6) {
                        Text("Cache: \(viewModel.cacheStats.entryCount) ảnh")
                            .font(.caption.weight(.semibold))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text(Formatters.fileSize(viewModel.cacheStats.databaseSizeBytes))
                            .font(.caption2.weight(.medium))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.secondaryText)
                    }

                    Button("Xóa cache") {
                        showClearCacheConfirm = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(viewModel.isScanning || viewModel.isPerformingAction || viewModel.isCompressing)
                } else {
                    Text("Cache: chưa có dữ liệu")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                }

                if let duration = viewModel.lastScanDuration, viewModel.hasScannedOnce && !viewModel.isScanning {
                    Text(String(format: "Quét gần nhất: %.1fs · %d ảnh", duration, viewModel.totalScannedCount))
                        .font(.caption2)
                        .tabularDigits()
                        .foregroundStyle(DesignTokens.tertiaryText)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                    .stroke(DesignTokens.hairline, lineWidth: 1)
            )
            .padding(10)
        }
        .background(DesignTokens.sidebarBackground)
    }

    private func sidebarGroup(title: String, tabs: [AppTab]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            StudioSectionHeader(title)
                .padding(.horizontal, 10)
                .padding(.bottom, 2)

            ForEach(tabs) { tab in
                sidebarTabButton(tab)
            }
        }
    }

    private func sidebarTabButton(_ tab: AppTab) -> some View {
        let isSelected = viewModel.selectedTab == tab
        let badge = badgeCount(for: tab)

        return Button {
            viewModel.selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Color.white : DesignTokens.secondaryText)

                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? Color.white.opacity(0.22) : DesignTokens.mutedTagBackground,
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.white : DesignTokens.secondaryText)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: DesignTokens.controlRadius + 1)
                        .fill(DesignTokens.accentGradient)
                } else {
                    Color.clear
                }
            }
            .foregroundStyle(isSelected ? Color.white : DesignTokens.primaryText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func badgeCount(for tab: AppTab) -> Int {
        switch tab {
        case .library: return viewModel.allPhotos.count
        case .people: return viewModel.effectivePersonClusters.count
        case .visualSearch: return viewModel.visualSearchMatches.count
        case .junk: return viewModel.junkItems.count + viewModel.emptyAlbums.count
        case .similar: return viewModel.similarGroups.count
        case .compression: return viewModel.compressionCandidates.count
        case .storyPicker: return viewModel.storyPickedPhotos.count
        }
    }

    private func loadBrandIcon() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    // MARK: - Compact Single-Row Top Bar

    private var compactTopBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("Phạm vi")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DesignTokens.secondaryText)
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

            HStack(spacing: 6) {
                Text("Độ giống")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DesignTokens.secondaryText)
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
                .font(.caption.weight(.medium))
                .foregroundStyle(DesignTokens.primaryText)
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
                Button {
                    viewModel.startScan()
                } label: {
                    Text("Quét ngay")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isPerformingAction || viewModel.isCompressing)
                .opacity((viewModel.isPerformingAction || viewModel.isCompressing) ? 0.5 : 1.0)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 9)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Compact Live Scan Progress Bar

    private var scanProgressBar: some View {
        HStack(spacing: 12) {
            Text(viewModel.scanProgress.phase.isEmpty ? "Đang quét thư viện..." : viewModel.scanProgress.phase)
                .font(.caption.weight(.medium))
                .foregroundStyle(DesignTokens.primaryText)
                .lineLimit(1)

            ProgressView(value: viewModel.scanProgress.fraction)
                .progressViewStyle(.linear)
                .tint(DesignTokens.accent)
                .frame(maxWidth: 240)

            Spacer()

            if viewModel.scanProgress.total > 0 {
                Text(
                    "\(viewModel.scanProgress.completed) / \(viewModel.scanProgress.total) (\(Int((viewModel.scanProgress.fraction * 100).rounded()))%)"
                )
                .font(.caption.weight(.semibold))
                .tabularDigits()
                .foregroundStyle(DesignTokens.secondaryText)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 7)
        .background(DesignTokens.cardSurface)
    }

    // MARK: - Subtle Safety Footer Banner

    private var safetyFooterBanner: some View {
        HStack(spacing: 8) {
            Text("Mọi thao tác xóa đều chuyển vào Đã xóa gần đây (30 ngày) trong Apple Photos — an toàn, có thể hoàn tác.")
                .font(.caption)
                .foregroundStyle(DesignTokens.secondaryText)
                .lineLimit(1)
            Spacer()
            if viewModel.authStatus == .limited {
                StudioBadge("Truy cập Ảnh giới hạn", tint: DesignTokens.warning)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 7)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - High-Contrast Toast Pill

    private func toastOverlay(_ toast: ToastMessage) -> some View {
        Text(toast.text)
            .font(.callout.weight(.semibold))
            .foregroundStyle(toast.isError ? DesignTokens.destructive : DesignTokens.primaryText)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                    .stroke(toast.isError ? DesignTokens.destructive.opacity(0.6) : DesignTokens.accent.opacity(0.45), lineWidth: 1.2)
            )
    }
}
