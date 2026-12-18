import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct UserGuideView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var activeSection: GuideSection = .explore
    @State private var dontShowAgain: Bool = true

    private enum GuideSection: String, CaseIterable, Identifiable {
        case explore
        case clean
        case create

        var id: String { rawValue }

        func title(_ lang: AppLanguage) -> String {
            switch self {
            case .explore:
                return L("1. Khám phá & Tìm kiếm", "1. Explore & Search", lang: lang)
            case .clean:
                return L("2. Dọn dẹp & Tiết kiệm", "2. Clean & Save Space", lang: lang)
            case .create:
                return L("3. Sáng tạo & Mẹo dùng", "3. Create & Tips", lang: lang)
            }
        }
    }

    private struct FeatureCardItem: Identifiable {
        let id: String
        let title: String
        let badge: String
        let badgeTint: Color
        let description: String
        let highlights: [String]
        let targetTab: AppTab?
    }

    private static let brandIcon: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }()

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBand
            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            sectionTabBar
            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(cards(for: activeSection)) { item in
                        featureCard(item)
                    }
                }
                .padding(18)
            }
            .background(DesignTokens.canvasBackground)

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            footerBand
        }
        .frame(minWidth: 780, idealWidth: 860, minHeight: 580, idealHeight: 640)
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Header

    private var headerBand: some View {
        HStack(spacing: 14) {
            if let icon = Self.brandIcon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(viewModel.t("Chào mừng đến với MacPhotosClean", "Welcome to MacPhotosClean"))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(DesignTokens.primaryText)
                    StudioBadge("Offline AI", tint: DesignTokens.accent)
                }

                Text(
                    viewModel.t(
                        "Quét 100% offline trên Apple Silicon · Xóa an toàn vào Đã xóa gần đây 30 ngày",
                        "100% offline on Apple Silicon · Safe deletions move to Recently Deleted (30 days)"
                    )
                )
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
            }

            Spacer()

            Picker("Language", selection: $viewModel.appLanguage) {
                Text("VI").tag(AppLanguage.vi)
                Text("EN").tag(AppLanguage.en)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 84)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Section Switcher

    private var sectionTabBar: some View {
        HStack(spacing: 8) {
            ForEach(GuideSection.allCases) { section in
                QuietFilterChip(
                    title: section.title(viewModel.appLanguage),
                    isSelected: activeSection == section
                ) {
                    activeSection = section
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Feature Card

    private func featureCard(_ item: FeatureCardItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(DesignTokens.primaryText)

                StudioBadge(item.badge, tint: item.badgeTint)

                Spacer()

                if let tab = item.targetTab {
                    Button {
                        viewModel.jumpToTabFromGuide(tab)
                    } label: {
                        Text(viewModel.t("Mở ngay →", "Open →"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(DesignTokens.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                            .foregroundStyle(DesignTokens.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(item.description)
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(item.highlights, id: \.self) { point in
                    HStack(alignment: .top, spacing: 7) {
                        Circle()
                            .fill(item.badgeTint)
                            .frame(width: 5, height: 5)
                            .padding(.top, 6)
                        Text(point)
                            .font(.caption)
                            .foregroundStyle(DesignTokens.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(DesignTokens.hairline, lineWidth: 1)
        )
    }

    // MARK: - Footer

    private var footerBand: some View {
        HStack(spacing: 12) {
            Toggle(
                viewModel.t("Không tự mở hướng dẫn lần sau", "Don't show automatically on next launch"),
                isOn: $dontShowAgain
            )
            .toggleStyle(.checkbox)
            .font(.callout)
            .foregroundStyle(DesignTokens.secondaryText)

            Spacer()

            if activeSection != .create {
                Button(viewModel.t("Tiếp theo", "Next")) {
                    switch activeSection {
                    case .explore:
                        activeSection = .clean
                    case .clean:
                        activeSection = .create
                    case .create:
                        break
                    }
                }
                .buttonStyle(.bordered)
            }

            Button {
                viewModel.dismissUserGuide(dontShowAgain: dontShowAgain)
            } label: {
                Text(viewModel.t("Bắt đầu sử dụng", "Get Started"))
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Section Data

    private func cards(for section: GuideSection) -> [FeatureCardItem] {
        switch section {
        case .explore:
            return [
                FeatureCardItem(
                    id: "library",
                    title: viewModel.t("Thư viện", "Library"),
                    badge: viewModel.t("OCR & Tìm ngữ nghĩa", "OCR & Semantic Search"),
                    badgeTint: DesignTokens.accent,
                    description: viewModel.t(
                        "Duyệt toàn bộ ảnh & video tốc độ 60-120fps, lọc nhanh theo Chủ đề AI hoặc Khuôn mặt, và tìm kiếm tức thì không dấu.",
                        "Browse your full library at 60-120fps, filter by offline AI Categories or People, and search instantly across OCR and scenes."
                    ),
                    highlights: [
                        viewModel.t(
                            "Tìm chữ trong ảnh (OCR): gõ \"hoa don\", \"wifi\", \"slide\" để tìm ảnh chụp màn hình và tài liệu ngay lập tức.",
                            "Live Text OCR: search \"receipt\", \"wifi\", or \"invoice\" to locate screenshots and documents immediately."
                        ),
                        viewModel.t(
                            "Tìm theo số người & cảnh vật: gõ \"2 người\", \"1 người\", \"không có người\", \"biển\", \"cafe\" hoặc \"2 người biển\".",
                            "Face-count & scene intents: search \"2 people\", \"1 person\", \"no people\", \"beach\", \"coffee\", or combined \"2 people beach\"."
                        )
                    ],
                    targetTab: .library
                ),
                FeatureCardItem(
                    id: "people",
                    title: viewModel.t("Chọn People", "People Studio"),
                    badge: "512-D ArcFace",
                    badgeTint: DesignTokens.accentViolet,
                    description: viewModel.t(
                        "Nhận diện khuôn mặt 512-D CoreML chạy trực tiếp trên Apple Neural Engine — gom chính xác cùng 1 người qua nhiều góc mặt, kiểu tóc và ánh sáng.",
                        "Offline 512-D CoreML ArcFace recognition on Apple Neural Engine — accurately groups one person across lighting, glasses, and angles."
                    ),
                    highlights: [
                        viewModel.t(
                            "Quy trình A -> A+B: bấm chọn mẫu A ở cột trái, chuyển qua tab \"Tìm & Link ảnh bị hụt\" để nối thêm mẫu B, C.",
                            "Iterative A -> A+B linking: pick seed A on the left, then link missed photos in \"Find & Link Missed\" to expand the group."
                        ),
                        viewModel.t(
                            "Loại trừ đối nghịch: bấm X hoặc \"Loại người này\" để dạy bộ lọc loại sạch người khác; bật \"Chỉ ảnh chụp 1 mình\" hoặc \"Ẩn mặt nhỏ (PiP)\" khi cần.",
                            "Contrastive exclusion: mark any wrong match or face card to reject that other person globally, or filter solo/corner-PiP shots."
                        )
                    ],
                    targetTab: .people
                ),
                FeatureCardItem(
                    id: "visualSearch",
                    title: viewModel.t("Tìm ảnh tương tự", "Visual Search"),
                    badge: "< 0.1s",
                    badgeTint: DesignTokens.keep,
                    description: viewModel.t(
                        "Tìm ngược mọi ảnh giống hệt hoặc cùng bối cảnh trong bộ nhớ đệm SQLite chỉ trong chưa đầy 0.1 giây.",
                        "Reverse-search your SQLite feature-print index in under 0.1 seconds to find matching angles or duplicate copies."
                    ),
                    highlights: [
                        viewModel.t(
                            "Kéo thả bất kỳ ảnh nào từ Finder/trình duyệt vào khung mẫu, hoặc chuột phải bất kỳ ảnh nào trong app -> \"Tìm ảnh tương tự\".",
                            "Drag and drop any image from Finder or browser, or right-click any photo inside the app -> \"Find Similar Photos\"."
                        ),
                        viewModel.t(
                            "Kéo thanh ngưỡng giống (50% - 95%) để thu hẹp hoặc mở rộng kết quả theo thời gian thực.",
                            "Adjust the similarity threshold slider (50% - 95%) live without re-scanning."
                        )
                    ],
                    targetTab: .visualSearch
                )
            ]

        case .clean:
            return [
                FeatureCardItem(
                    id: "storage",
                    title: viewModel.t("Dung lượng", "Storage Insights"),
                    badge: viewModel.t("Tổng quan", "Overview"),
                    badgeTint: DesignTokens.accent,
                    description: viewModel.t(
                        "Nhìn rõ ngay nhóm nào đang chiếm nhiều dung lượng nhất trong thư viện và ước tính số GB có thể giải phóng.",
                        "See exactly which categories take up the most space and how many gigabytes you can safely reclaim."
                    ),
                    highlights: [
                        viewModel.t(
                            "Phân tích chi tiết Video nặng, Live Photos, Screenshots, Ảnh trùng lặp, Ảnh mờ và RAW — bấm vào từng dòng để nhảy thẳng tới nơi xử lý.",
                            "Tracks Heavy Videos, Live Photos, Screenshots, Duplicates, Blurry/Low-Quality, and RAW — click any row to jump straight to it."
                        ),
                        viewModel.t(
                            "Danh sách Top 20 tệp nặng nhất kèm nút Xem lớn và Nén nhanh chỉ với 1 bấm.",
                            "Includes Top 20 Largest Files with 1-click Preview and Compress actions."
                        )
                    ],
                    targetTab: .storage
                ),
                FeatureCardItem(
                    id: "junk",
                    title: viewModel.t("Dọn rác", "Junk Cleaner"),
                    badge: viewModel.t("An toàn 30 ngày", "30-Day Safe"),
                    badgeTint: DesignTokens.warning,
                    description: viewModel.t(
                        "Phát hiện ảnh chụp màn hình, ảnh mờ/tối và video nặng kèm bộ lọc tách riêng ảnh không có người.",
                        "Finds screenshots, blurry/dark shots, heavy videos, and empty albums with a dedicated non-people filter."
                    ),
                    highlights: [
                        viewModel.t(
                            "Bấm bộ lọc \"Không có người\" hoặc nút \"Chọn tất cả không phải người\" để dọn sạch rác mà không lo xóa nhầm ảnh kỷ niệm.",
                            "Use the \"No People\" filter or 1-click \"Select All Non-People\" to clean clutter without risking portraits."
                        ),
                        viewModel.t(
                            "Tự phát hiện và dọn sạch các album rỗng (0 ảnh) như Instagram (0), CapCut (0) mà không chạm vào ảnh nào.",
                            "Detects and removes empty 0-photo albums safely without touching any photos."
                        )
                    ],
                    targetTab: .junk
                ),
                FeatureCardItem(
                    id: "similar",
                    title: viewModel.t("Ảnh tương tự", "Similar Picker"),
                    badge: viewModel.t("Độ giống & Auto-Mark", "Match & Auto-Mark"),
                    badgeTint: DesignTokens.destructive,
                    description: viewModel.t(
                        "Gom các loạt ảnh chụp liên tiếp và ảnh trùng; chỉnh Độ giống (Chặt/Vừa/Rộng) & Gom trùng khác ngày ngay trong thanh công cụ của tab này.",
                        "Groups burst shots and duplicates; tune Match Sensitivity (Tight/Medium/Wide) and Cross-day duplicates directly inside this tab."
                    ),
                    highlights: [
                        viewModel.t(
                            "Chọn luật tự chấm ảnh đẹp (Auto-Mark), bật \"Gộp Yêu thích & Album\" để không mất tim/album từ bản trùng, hoặc gom vào \"Album Xem lại\" trước khi xóa.",
                            "Choose Auto-Mark tie-breakers, enable \"Merge Favorites & Albums\" to preserve metadata, or stage duplicates in a Review Album first."
                        ),
                        viewModel.t(
                            "Hỗ trợ \"Giữ cả nhóm\", Shift+Click chọn dải, và phím tắt 1-9 (chọn giữ), Space (xem lớn), Enter (chốt nhóm).",
                            "Supports \"Keep Group\", Shift+Click range selection, and keyboard shortcuts 1-9 (toggle keep), Space (preview), Enter (commit)."
                        )
                    ],
                    targetTab: .similar
                ),
                FeatureCardItem(
                    id: "compression",
                    title: viewModel.t("Nén & Tiết kiệm", "Compression"),
                    badge: "HEIC & H.265",
                    badgeTint: DesignTokens.keep,
                    description: viewModel.t(
                        "Nén phần cứng ảnh HEIC & Video HEVC/H.265 và chuyển Live Photo sang ảnh tĩnh HEIC giữ nguyên ngày chụp, GPS và album.",
                        "Hardware HEIC/H.265 compression and Live Photo to static HEIC conversion while preserving capture date, GPS, favorites, and albums."
                    ),
                    highlights: [
                        viewModel.t(
                            "Bấm \"Xem trước\" trên ảnh để kéo thanh trượt so sánh Trước/Sau và kiểm tra dung lượng thực tế trước khi chạy hàng loạt.",
                            "Click \"Preview\" on any photo for an interactive Before/After split slider and exact byte savings before batch processing."
                        ),
                        viewModel.t(
                            "Tự động bỏ qua tệp tiết kiệm dưới 15%; bản gốc luôn được chuyển vào Đã xóa gần đây (30 ngày).",
                            "Automatically skips files saving under 15%; originals always move safely into Recently Deleted (30 days)."
                        )
                    ],
                    targetTab: .compression
                )
            ]

        case .create:
            return [
                FeatureCardItem(
                    id: "storyPicker",
                    title: viewModel.t("Chọn ảnh & Video", "Story & Video"),
                    badge: "1080p MP4",
                    badgeTint: DesignTokens.favorite,
                    description: viewModel.t(
                        "Tự động lọc ra 20-80 ảnh đẹp nhất trải đều theo dòng thời gian cho 1 người hoặc ảnh chụp chung nhiều người, rồi dựng Video 1080p offline.",
                        "Auto-picks 20-80 best photos across your timeline for one person or group shots, then renders a 1080p MP4 offline."
                    ),
                    highlights: [
                        viewModel.t(
                            "Bật \"Kèm ảnh toàn thân/cảnh cùng chuyến đi\" để không bỏ lỡ ảnh biển/du lịch chụp xa hoặc quay lưng trong cùng ngày đi chơi.",
                            "Enable \"Include Same-Trip Full-Body/Scenic\" so distant beach and travel shots from the same outing stay included."
                        ),
                        viewModel.t(
                            "Bấm \"Xáo trộn\" để đảo thứ tự ngẫu nhiên, lưu thành Album Photos, xuất thư mục đánh số (001_yyyy-MM-dd.jpg) hoặc tạo Video 1080p có Ken Burns & nhạc nền.",
                            "Click \"Shuffle\" anytime, sync to a custom Photos album, export numbered files, or render a 1080p Ken Burns video with background music."
                        )
                    ],
                    targetTab: .storyPicker
                ),
                FeatureCardItem(
                    id: "scopeAndFolder",
                    title: viewModel.t("Phạm vi quét & Thư mục ngoài", "Scan Scope & External Folders"),
                    badge: viewModel.t("Linh hoạt", "Flexible"),
                    badgeTint: DesignTokens.accent,
                    description: viewModel.t(
                        "Chọn phạm vi ở thanh trên (30 ngày, 90 ngày, 1 năm, Tất cả ảnh, Album) hoặc quét trực tiếp thư mục trên máy / ổ cứng di động.",
                        "Choose your scope in the top bar (30 days, 90 days, 1 year, All Photos, Album) or scan any local folder or external drive."
                    ),
                    highlights: [
                        viewModel.t(
                            "Bấm \"Mở thư mục ngoài...\" trên thanh trên để quét ảnh/video ngoài Apple Photos — mọi thao tác xóa sẽ đưa vào Thùng rác macOS (Trash).",
                            "Click \"Open Folder...\" in the top bar to scan external drives — deletions always move reversibly to macOS Trash."
                        ),
                        viewModel.t(
                            "Bạn có thể mở lại bảng Hướng dẫn này bất cứ lúc nào từ nút \"Hướng dẫn sử dụng\" ở cuối thanh bên trái.",
                            "You can reopen this guide anytime from the \"User Guide\" button at the bottom of the left sidebar."
                        )
                    ],
                    targetTab: nil
                )
            ]
        }
    }
}
