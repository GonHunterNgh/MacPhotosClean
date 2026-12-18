import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct ContentView: View {
    @Bindable public var viewModel: AppViewModel
    @State private var showClearCacheConfirm = false
    @State private var showSidebar = true

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            if !viewModel.isAuthorized && !viewModel.isFolderScope {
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
            viewModel.t("Đã xảy ra lỗi", "An Error Occurred"),
            isPresented: Binding(
                get: { viewModel.errorAlertMessage != nil },
                set: { if !$0 { viewModel.errorAlertMessage = nil } }
            )
        ) {
            Button(viewModel.t("Đã hiểu", "OK"), role: .cancel) {
                viewModel.errorAlertMessage = nil
            }
        } message: {
            Text(viewModel.errorAlertMessage ?? "")
        }
        .alert(viewModel.t("Xóa bộ nhớ đệm?", "Clear Analysis Cache?"), isPresented: $showClearCacheConfirm) {
            Button(viewModel.t("Hủy", "Cancel"), role: .cancel) {}
            Button(viewModel.t("Xóa cache", "Clear Cache"), role: .destructive) {
                Task { await viewModel.clearAnalysisCache() }
            }
        } message: {
            Text(
                viewModel.t(
                    "Xóa bộ nhớ đệm? Lần quét tới sẽ phân tích lại ảnh từ đầu; không ảnh hưởng đến Apple Photos.",
                    "Clear local cache? The next scan will re-analyze photos from scratch; Apple Photos is unaffected."
                )
            )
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
                Text(viewModel.t("MacPhotosClean cần quyền truy cập Apple Photos", "MacPhotosClean Needs Apple Photos Access"))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)

                Text(permissionExplanation)
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 500)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(viewModel.t("• 100% xử lý offline trên máy bằng Apple Vision — không tải ảnh lên mạng.", "• 100% offline on-device processing with Apple Vision — no cloud uploads."))
                Text(viewModel.t("• Mọi thao tác xóa đều chuyển vào \"Đã xóa gần đây\" (30 ngày), có thể hoàn tác.", "• All deletions move safely to \"Recently Deleted\" (30 days), fully reversible."))
                Text(viewModel.t("• Duyệt thư viện theo Chủ đề & Người, tìm OCR & ngữ nghĩa, phân tích dung lượng, nén HEIC/H.265 và tạo video 1080p.", "• Browse by Category & People, OCR & semantic search, Storage Insights, HEIC/H.265 compression, and 1080p slideshow maker."))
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
                    Button(viewModel.t("Mở Cài đặt Hệ thống", "Open System Settings")) {
                        viewModel.openSystemSettingsPhotos()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.accent)
                    .controlSize(.large)

                    Button(viewModel.t("Kiểm tra lại quyền", "Check Again")) {
                        Task { await viewModel.refreshPermissionStatus() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button(viewModel.t("Cấp quyền truy cập Ảnh", "Grant Photos Access")) {
                        Task { await viewModel.requestPermission() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.accent)
                    .controlSize(.large)
                }

                Button(L10n.openFolderButton(viewModel.appLanguage)) {
                    pickExternalFolder()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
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
            return viewModel.t(
                "Quyền truy cập Thư viện Ảnh hiện đang bị tắt. Hãy mở Cài đặt Hệ thống → Quyền riêng tư & Bảo mật → Ảnh và bật cho MacPhotosClean.",
                "Photos library access is disabled. Open System Settings → Privacy & Security → Photos and enable MacPhotosClean."
            )
        case .restricted:
            return viewModel.t(
                "Quyền truy cập Thư viện Ảnh đang bị giới hạn bởi cài đặt hệ thống (Screen Time / MDM).",
                "Photos library access is restricted by system settings (Screen Time / MDM)."
            )
        default:
            return viewModel.t(
                "Ứng dụng cần quyền đọc và sắp xếp Thư viện Ảnh để dọn ảnh rác, gom ảnh tương tự, phân loại chủ đề/người và tạo video kỷ niệm.",
                "Grant access to clean junk photos, deduplicate similar bursts, browse by People & OCR, compress media, or scan an external folder."
            )
        }
    }

    // MARK: - Main Studio Workspace (Standard Titled Window — Zero Titlebar Overlap)

    private var mainWorkspaceView: some View {
        HStack(spacing: 0) {
            if showSidebar {
                sidebarView
                    .frame(width: 236)
                    .frame(maxHeight: .infinity)

                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
            }

            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    compactTopBar
                        .coachmarkTarget(.topScanBar)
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
                        case .storage:
                            StorageInsightsView(viewModel: viewModel)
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DesignTokens.canvasBackground)

                if let toast = viewModel.toastMessage {
                    toastOverlay(toast)
                        .padding(.bottom, 40)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(DesignTokens.canvasBackground)
        .overlayPreferenceValue(CoachmarkTargetPreferenceKey.self) { anchors in
            if viewModel.isWalkthroughActive {
                InteractiveWalkthroughOverlay(viewModel: viewModel, anchors: anchors)
            }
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

                VStack(alignment: .leading, spacing: 2) {
                    Text("MacPhotosClean")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Text("Apple Photos Offline AI")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DesignTokens.tertiaryText)
                        .lineLimit(1)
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
                    sidebarGroup(title: L10n.sidebarExplore(viewModel.appLanguage), tabs: [.library, .people, .visualSearch])
                    sidebarGroup(title: L10n.sidebarCleanUp(viewModel.appLanguage), tabs: [.storage, .junk, .similar, .compression])
                    sidebarGroup(title: L10n.sidebarCreate(viewModel.appLanguage), tabs: [.storyPicker])
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }

            Spacer(minLength: 8)

            // Session Savings Card
            if viewModel.deletedCountThisSession > 0 || viewModel.freedBytesThisSession > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.t("PHIÊN NÀY", "THIS SESSION"))
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(DesignTokens.keep)
                    if viewModel.deletedCountThisSession > 0 {
                        Text(viewModel.t("Đã dọn: \(viewModel.deletedCountThisSession) ảnh", "Cleaned: \(viewModel.deletedCountThisSession) items"))
                            .font(.caption.weight(.medium))
                            .tabularDigits()
                            .foregroundStyle(DesignTokens.primaryText)
                    }
                    if viewModel.freedBytesThisSession > 0 {
                        Text(viewModel.t("Tiết kiệm: ~\(Formatters.fileSize(viewModel.freedBytesThisSession))", "Saved: ~\(Formatters.fileSize(viewModel.freedBytesThisSession))"))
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
                        Text(viewModel.t("Cache: \(viewModel.cacheStats.entryCount) ảnh", "Cache: \(viewModel.cacheStats.entryCount) photos"))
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

                    Button(viewModel.t("Xóa cache", "Clear Cache")) {
                        showClearCacheConfirm = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(viewModel.isScanning || viewModel.isPerformingAction || viewModel.isCompressing)
                } else {
                    Text(viewModel.t("Cache: chưa có dữ liệu", "Cache: empty"))
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                }

                if let duration = viewModel.lastScanDuration, viewModel.hasScannedOnce && !viewModel.isScanning {
                    Text(
                        viewModel.appLanguage == .vi
                            ? String(format: "Quét gần nhất: %.1fs · %d ảnh", duration, viewModel.totalScannedCount)
                            : String(format: "Last scan: %.1fs · %d items", duration, viewModel.totalScannedCount)
                    )
                    .font(.caption2)
                    .tabularDigits()
                    .foregroundStyle(DesignTokens.tertiaryText)
                }

                Divider()
                    .padding(.vertical, 1)

                Button {
                    viewModel.startWalkthrough()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "book.pages")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DesignTokens.accent)
                        Text(viewModel.t("Hướng dẫn sử dụng", "User Guide"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DesignTokens.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.tertiaryText)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Sleek Compact Bilingual VI | EN Toggle
                HStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                    Text(viewModel.t("Ngôn ngữ", "Language"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                    Spacer(minLength: 4)
                    Picker("Language", selection: $viewModel.appLanguage) {
                        Text("VI").tag(AppLanguage.vi)
                        Text("EN").tag(AppLanguage.en)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 78)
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

                Text(tab.title(lang: viewModel.appLanguage))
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
        case .storage: return 0
        case .junk: return viewModel.junkItems.count + viewModel.emptyAlbums.count
        case .similar: return viewModel.similarGroups.count
        case .compression: return viewModel.compressionCandidates.count
        case .storyPicker: return viewModel.storyPickedPhotos.count
        }
    }

    private func pickExternalFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.title = viewModel.t("Chọn thư mục ảnh hoặc ổ đĩa ngoài", "Select Photo Folder or External Drive")
        panel.prompt = viewModel.t("Quét thư mục", "Scan Folder")
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.openExternalFolder(url)
        }
    }

    private static let cachedBrandIcon: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }()

    private func loadBrandIcon() -> NSImage? {
        Self.cachedBrandIcon ?? NSApp.applicationIconImage
    }

    // MARK: - Compact Single-Row Top Bar

    private var compactTopBar: some View {
        HStack(alignment: .center, spacing: 12) {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showSidebar.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .frame(width: 26, height: 24)
                        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                                .stroke(DesignTokens.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(showSidebar ? viewModel.t("Ẩn thanh bên", "Hide Sidebar") : viewModel.t("Hiện thanh bên", "Show Sidebar"))

                HStack(spacing: 6) {
                    Text(L10n.scopeLabel(viewModel.appLanguage))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .noWrap()

                    Picker(L10n.scopeLabel(viewModel.appLanguage), selection: $viewModel.selectedScope) {
                        Text(ScopeOption.last30Days.label(lang: viewModel.appLanguage)).tag(ScopeOption.last30Days)
                        Text(ScopeOption.last90Days.label(lang: viewModel.appLanguage)).tag(ScopeOption.last90Days)
                        Text(ScopeOption.lastYear.label(lang: viewModel.appLanguage)).tag(ScopeOption.lastYear)
                        Text(ScopeOption.allPhotos.label(lang: viewModel.appLanguage)).tag(ScopeOption.allPhotos)

                        if let folderURL = viewModel.externalFolderURL {
                            Divider()
                            Text(ScopeOption.folder(folderURL).label(lang: viewModel.appLanguage))
                                .tag(ScopeOption.folder(folderURL))
                        }

                        if !viewModel.albums.isEmpty {
                            Divider()
                            ForEach(viewModel.albums) { album in
                                Text("\(album.title) (\(album.count))")
                                    .tag(ScopeOption.album(id: album.id, title: album.title))
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    .disabled(viewModel.isScanning)
                }

                Button {
                    pickExternalFolder()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                        Text(L10n.openFolderButton(viewModel.appLanguage))
                            .font(.caption.weight(.medium))
                            .noWrap()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .disabled(viewModel.isScanning)
                .help(viewModel.t("Quét ảnh từ thư mục ngoài hoặc thẻ nhớ / ổ cứng ngoài (không cần nhập vào Apple Photos)", "Scan photos from a local folder, SD card, or external drive"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if viewModel.isScanning {
                Button(L10n.stopScan(viewModel.appLanguage)) {
                    viewModel.cancelScan()
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.destructive)
                .controlSize(.regular)
                .noWrap()
            } else {
                Button {
                    viewModel.startScan()
                } label: {
                    Text(L10n.scanNow(viewModel.appLanguage))
                        .font(.callout.weight(.semibold))
                        .noWrap()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .noWrap()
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
            Text(
                viewModel.isFolderScope
                    ? L10n.safetyFooterFolder(viewModel.appLanguage)
                    : L10n.safetyFooterPhotos(viewModel.appLanguage)
            )
            .font(.caption)
            .foregroundStyle(DesignTokens.secondaryText)
            .lineLimit(1)
            Spacer()
            if viewModel.authStatus == .limited && !viewModel.isFolderScope {
                StudioBadge(viewModel.t("Truy cập Ảnh giới hạn", "Limited Photos Access"), tint: DesignTokens.warning)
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
