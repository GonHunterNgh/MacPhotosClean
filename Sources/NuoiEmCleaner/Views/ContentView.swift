import SwiftUI
@preconcurrency import AppKit
import NuoiEmCore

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
        VStack(spacing: 20) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 96, height: 96)
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 42))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: 8) {
                Text("NuoiEm Cleaner cần quyền truy cập Apple Photos")
                    .font(.title2.bold())

                Text(permissionExplanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }

            VStack(alignment: .leading, spacing: 8) {
                Label("100% xử lý offline trên máy bằng Apple Vision — không tải ảnh lên mạng.", systemImage: "lock.shield.fill")
                Label("Mọi thao tác xóa đều chuyển vào \"Đã xóa gần đây\" (30 ngày), có thể hoàn tác.", systemImage: "arrow.uturn.backward.circle.fill")
                Label("Duyệt thư viện theo Chủ đề & Người, tìm ảnh tương tự < 0.1s và nén tiết kiệm dung lượng.", systemImage: "sparkles")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
            )

            HStack(spacing: 12) {
                if viewModel.authStatus == .denied || viewModel.authStatus == .restricted {
                    Button {
                        viewModel.openSystemSettingsPhotos()
                    } label: {
                        Label("Mở Cài đặt Hệ thống", systemImage: "gearshape.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Kiểm tra lại quyền") {
                        Task { await viewModel.refreshPermissionStatus() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button {
                        Task { await viewModel.requestPermission() }
                    } label: {
                        Label("Cấp quyền truy cập Ảnh", systemImage: "checkmark.shield.fill")
                            .font(.callout.weight(.semibold))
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
    }

    private var permissionExplanation: String {
        switch viewModel.authStatus {
        case .denied:
            return "Quyền truy cập Thư viện Ảnh hiện đang bị tắt. Hãy mở Cài đặt Hệ thống → Quyền riêng tư & Bảo mật → Ảnh và bật cho NuoiEm Cleaner."
        case .restricted:
            return "Quyền truy cập Thư viện Ảnh đang bị giới hạn bởi cài đặt hệ thống (Screen Time / MDM)."
        default:
            return "Ứng dụng cần quyền đọc và sắp xếp Thư viện Ảnh để quét ảnh rác, nhóm ảnh chụp tương tự, phân loại chủ đề/người và lưu ảnh đẹp vào album \"QuaTangEm\"."
        }
    }

    // MARK: - Main NavigationSplitView Sidebar Shell

    private var mainWorkspaceView: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebarView
                .navigationSplitViewColumnWidth(min: 215, ideal: 232, max: 265)
        } detail: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    compactTopBar
                    if viewModel.isScanning {
                        Divider()
                        scanProgressBar
                    }
                    Divider()

                    // Active Tab Content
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
                        case .curated:
                            CuratedAlbumView(viewModel: viewModel)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()
                    safetyFooterBanner
                }

                if let toast = viewModel.toastMessage {
                    toastOverlay(toast)
                        .padding(.bottom, 40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage?.id)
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

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            // Brand Header
            HStack(spacing: 9) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("NuoiEm Cleaner")
                        .font(.headline)
                    Text("Apple Photos Offline AI")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()

            // 6 Navigation Tabs
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(AppTab.allCases) { tab in
                        sidebarTabButton(tab)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }

            Spacer(minLength: 8)

            // Session Savings Summary
            if viewModel.deletedCountThisSession > 0 || viewModel.freedBytesThisSession > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Phiên làm việc này", systemImage: "leaf.fill")
                        .font(.caption2.bold())
                        .foregroundStyle(.green)
                    if viewModel.deletedCountThisSession > 0 {
                        Text("Đã dọn: \(viewModel.deletedCountThisSession) ảnh")
                            .font(.caption)
                    }
                    if viewModel.freedBytesThisSession > 0 {
                        Text("Tiết kiệm: ~\(Formatters.fileSize(viewModel.freedBytesThisSession))")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Divider()

            // Cache Status Pill & Clear Button at Bottom of Sidebar
            VStack(alignment: .leading, spacing: 6) {
                if viewModel.cacheStats.entryCount > 0 {
                    HStack(spacing: 6) {
                        Text("💾 Cache: \(viewModel.cacheStats.entryCount) ảnh")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .lineLimit(1)
                        Spacer()
                        Text(Formatters.fileSize(viewModel.cacheStats.databaseSizeBytes))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        showClearCacheConfirm = true
                    } label: {
                        Label("Xóa cache", systemImage: "trash")
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isScanning || viewModel.isPerformingAction || viewModel.isCompressing)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "internaldrive")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Cache chưa có dữ liệu")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let duration = viewModel.lastScanDuration, viewModel.hasScannedOnce && !viewModel.isScanning {
                    Text(String(format: "Quét gần nhất: %.1fs (%d ảnh)", duration, viewModel.totalScannedCount))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(12)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))
    }

    private func sidebarTabButton(_ tab: AppTab) -> some View {
        let isSelected = viewModel.selectedTab == tab
        let badge = badgeCount(for: tab)
        let tint = badgeColor(for: tab)

        return Button {
            viewModel.selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.systemImage)
                    .font(.callout)
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? .white : (tab == .curated ? .pink : tint))

                Text(tab.title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)

                Spacer()

                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.bold().monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? Color.white.opacity(0.24) : tint.opacity(0.15),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? .white : tint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                isSelected ? Color.accentColor : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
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
        case .curated: return viewModel.curatedAssetIDs.count
        }
    }

    private func badgeColor(for tab: AppTab) -> Color {
        switch tab {
        case .library: return .accentColor
        case .junk: return .orange
        case .similar: return .blue
        case .visualSearch: return .purple
        case .compression: return .teal
        case .curated: return .pink
        }
    }

    // MARK: - Compact Single-Row Top Bar

    private var compactTopBar: some View {
        HStack(spacing: 10) {
            // Scope Picker (only non-empty albums)
            HStack(spacing: 5) {
                Text("Phạm vi:")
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

            // Similarity Sensitivity Segmented Control
            HStack(spacing: 5) {
                Text("Độ giống:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Độ nhạy ảnh tương tự", selection: $viewModel.similarityPreset) {
                    ForEach(SimilarityPreset.allCases) { preset in
                        Text(preset.shortLabel).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 195)
                .disabled(viewModel.isScanning)
                .help("Chặt (0.45): rất giống · Vừa (0.65): khuyên dùng · Rộng (0.85): cùng bối cảnh")
            }

            // Cross-Day Duplicate Toggle
            Toggle("Gom trùng khác ngày", isOn: $viewModel.includeCrossDayDuplicates)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(viewModel.isScanning)
                .help("Bật để tìm cả ảnh trùng lặp lưu lại từ Zalo, Messenger hoặc tải về ở những ngày khác nhau (chỉ gom ảnh gần như giống hệt).")

            Spacer()

            // Primary Scan / Stop button
            if viewModel.isScanning {
                Button {
                    viewModel.cancelScan()
                } label: {
                    Label("Dừng", systemImage: "stop.fill")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.regular)
            } else {
                Button {
                    viewModel.startScan()
                } label: {
                    Label("Quét ngay", systemImage: "sparkle.magnifyingglass")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(viewModel.isPerformingAction || viewModel.isCompressing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Compact Live Scan Progress Bar

    private var scanProgressBar: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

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
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.06))
    }

    // MARK: - Subtle Safety Footer Banner

    private var safetyFooterBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.checkered")
                .font(.caption)
                .foregroundStyle(.green)
            Text("Mọi thao tác xóa đều chuyển vào Đã xóa gần đây (30 ngày) trong Apple Photos — an toàn, có thể hoàn tác.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if viewModel.authStatus == .limited {
                Text("Truy cập Ảnh giới hạn")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Toast Pill

    private func toastOverlay(_ toast: ToastMessage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: toast.systemImage)
                .foregroundStyle(toast.isError ? .red : .green)
            Text(toast.text)
                .font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}
