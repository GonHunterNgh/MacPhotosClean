import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

/// Live Spotlight Interactive Walkthrough ("Cầm tay chỉ việc") overlaid directly over the live macOS workspace.
public struct InteractiveWalkthroughOverlay: View {
    @Bindable public var viewModel: AppViewModel
    public let anchors: [CoachmarkTarget: Anchor<CGRect>]

    @State private var keyMonitor = LocalKeyMonitor()

    private struct WalkthroughStepContent {
        let index: Int
        let target: CoachmarkTarget
        let tabTitle: String
        let title: String
        let steps: [String]
        let proTip: String
    }

    public init(viewModel: AppViewModel, anchors: [CoachmarkTarget: Anchor<CGRect>]) {
        self.viewModel = viewModel
        self.anchors = anchors
    }

    public var body: some View {
        let stepIndex = min(max(0, viewModel.walkthroughStepIndex), AppViewModel.walkthroughTotalSteps - 1)
        let content = stepContent(for: stepIndex)
        let isLastStep = stepIndex == AppViewModel.walkthroughTotalSteps - 1

        GeometryReader { geo in
            let rawRect = anchors[content.target].map { geo[$0] }
            let cutoutRect: CGRect? = rawRect.flatMap { rect in
                guard rect.width > 4, rect.height > 4 else { return nil }
                let expanded = rect.insetBy(dx: -8, dy: -8)
                let clampedX = max(4, expanded.minX)
                let clampedY = max(4, expanded.minY)
                let clampedMaxX = min(geo.size.width - 4, expanded.maxX)
                let clampedMaxY = min(geo.size.height - 4, expanded.maxY)
                let w = max(0, clampedMaxX - clampedX)
                let h = max(0, clampedMaxY - clampedY)
                guard w > 8, h > 8 else { return nil }
                return CGRect(x: clampedX, y: clampedY, width: w, height: h)
            }

            let cardWidth: CGFloat = min(410, max(320, geo.size.width - 40))
            let estimatedCardHeight: CGFloat = 290
            let cardCenter = computeCardCenter(
                in: geo.size,
                cutout: cutoutRect,
                cardWidth: cardWidth,
                estimatedCardHeight: estimatedCardHeight
            )

            ZStack {
                // 1. Even-odd Spotlight Cutout Scrim
                spotlightScrim(in: geo.size, cutout: cutoutRect)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Keep focus cleanly inside walkthrough without accidental clicks underneath
                    }

                // 2. Crisp Accent Gradient Highlight Frame around live UI target
                if let cutout = cutoutRect {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(DesignTokens.accentGradient, lineWidth: 2.5)
                        .frame(width: cutout.width, height: cutout.height)
                        .position(x: cutout.midX, y: cutout.midY)
                        .allowsHitTesting(false)
                }

                // 3. Smart Floating Coachmark Card (clamped inside window bounds)
                coachmarkCard(content: content, stepIndex: stepIndex, isLastStep: isLastStep)
                    .frame(width: cardWidth)
                    .position(x: cardCenter.x, y: cardCenter.y)
            }
            .animation(.easeInOut(duration: 0.22), value: stepIndex)
        }
        .onAppear {
            keyMonitor.start { event in
                handleKeyEvent(event)
            }
        }
        .onDisappear {
            keyMonitor.stop()
        }
    }

    // MARK: - Even-Odd Spotlight Cutout

    private func spotlightScrim(in size: CGSize, cutout: CGRect?) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: size))
            if let cutout {
                path.addRoundedRect(in: cutout, cornerSize: CGSize(width: 10, height: 10))
            }
        }
        .fill(Color.black.opacity(0.48), style: FillStyle(eoFill: true))
    }

    // MARK: - Smart Card Placement

    private func computeCardCenter(
        in container: CGSize,
        cutout: CGRect?,
        cardWidth: CGFloat,
        estimatedCardHeight: CGFloat
    ) -> CGPoint {
        let padding: CGFloat = 20
        let gap: CGFloat = 16
        let halfW = cardWidth / 2
        let halfH = estimatedCardHeight / 2

        let minCenterX = min(container.width / 2, padding + halfW)
        let maxCenterX = max(container.width / 2, container.width - padding - halfW)
        let minCenterY = min(container.height / 2, padding + halfH)
        let maxCenterY = max(container.height / 2, container.height - padding - halfH)

        guard let cutout else {
            return CGPoint(x: container.width / 2, y: container.height / 2)
        }

        let candidateCenter: CGPoint

        // If spotlight is a tall left rail (e.g., People face column), place card cleanly to its right
        let isTallLeftColumn = cutout.height > container.height * 0.48
            && cutout.maxX < container.width * 0.62
            && (container.width - cutout.maxX - gap - padding) >= cardWidth * 0.85

        if isTallLeftColumn {
            candidateCenter = CGPoint(
                x: cutout.maxX + gap + halfW,
                y: max(minCenterY, min(maxCenterY, cutout.minY + halfH + 24))
            )
        } else if (container.height - cutout.maxY - gap - padding) >= estimatedCardHeight {
            // Preferred: right below spotlight
            candidateCenter = CGPoint(
                x: cutout.midX,
                y: cutout.maxY + gap + halfH
            )
        } else if (cutout.minY - gap - padding) >= estimatedCardHeight {
            // Above spotlight if near bottom
            candidateCenter = CGPoint(
                x: cutout.midX,
                y: cutout.minY - gap - halfH
            )
        } else if (container.width - cutout.maxX - gap - padding) >= cardWidth {
            // Right of spotlight
            candidateCenter = CGPoint(
                x: cutout.maxX + gap + halfW,
                y: cutout.midY
            )
        } else if (cutout.minX - gap - padding) >= cardWidth {
            // Left of spotlight
            candidateCenter = CGPoint(
                x: cutout.minX - gap - halfW,
                y: cutout.midY
            )
        } else {
            // Safe center fallback
            candidateCenter = CGPoint(x: container.width / 2, y: container.height / 2)
        }

        return CGPoint(
            x: min(max(candidateCenter.x, minCenterX), maxCenterX),
            y: min(max(candidateCenter.y, minCenterY), maxCenterY)
        )
    }

    // MARK: - Floating Coachmark Card

    private func coachmarkCard(
        content: WalkthroughStepContent,
        stepIndex: Int,
        isLastStep: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: Step pill + tab title + prominent Skip button
            HStack(spacing: 8) {
                StudioBadge(
                    viewModel.t(
                        "Bước \(stepIndex + 1) / \(AppViewModel.walkthroughTotalSteps)",
                        "Step \(stepIndex + 1) / \(AppViewModel.walkthroughTotalSteps)"
                    ),
                    tint: DesignTokens.accent,
                    filled: true
                )

                Text(content.tabTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .lineLimit(1)

                Spacer()

                Button(viewModel.t("Bỏ qua", "Skip")) {
                    viewModel.skipWalkthrough()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .noWrap()
                .help(viewModel.t("Đóng hướng dẫn ngay (Esc)", "Skip tour immediately (Esc)"))
            }

            if viewModel.isShowingSampleTourData {
                HStack(spacing: 6) {
                    StudioBadge(
                        viewModel.t("Dữ liệu mẫu minh họa", "Interactive Sample Data"),
                        tint: DesignTokens.warning
                    )
                    Text(
                        viewModel.t(
                            "Tự động ẩn khi bạn hoàn tất hoặc bấm Bỏ qua.",
                            "Clears automatically when you finish or skip."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .lineLimit(1)
                }
            }

            // Clickable step progress dots
            HStack(spacing: 5) {
                ForEach(0..<AppViewModel.walkthroughTotalSteps, id: \.self) { idx in
                    Button {
                        viewModel.goToWalkthroughStep(idx)
                    } label: {
                        Capsule()
                            .fill(idx == stepIndex ? DesignTokens.accent : (idx < stepIndex ? DesignTokens.accent.opacity(0.45) : DesignTokens.hairline))
                            .frame(width: idx == stepIndex ? 22 : 8, height: 6)
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.t("Chuyển sang Bước \(idx + 1)", "Jump to Step \(idx + 1)"))
                }
                Spacer()
            }

            // Step title
            Text(content.title)
                .font(.headline.weight(.bold))
                .foregroundStyle(DesignTokens.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            // Numbered hands-on action steps
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(content.steps.enumerated()), id: \.offset) { idx, stepText in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(idx + 1)")
                            .font(.caption2.weight(.bold))
                            .tabularDigits()
                            .frame(width: 18, height: 18)
                            .background(DesignTokens.accent.opacity(0.16), in: Circle())
                            .foregroundStyle(DesignTokens.accent)

                        Text(stepText)
                            .font(.callout)
                            .foregroundStyle(DesignTokens.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // 1-line Pro Tip pill
            HStack(alignment: .top, spacing: 6) {
                Text(viewModel.t("Mẹo:", "Tip:"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DesignTokens.keep)
                Text(content.proTip)
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignTokens.panelBackground, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.controlRadius)
                    .stroke(DesignTokens.hairline, lineWidth: 1)
            )

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            // Footer: Skip Tour + Back + Next / Start Using
            HStack(spacing: 8) {
                Button(viewModel.t("Bỏ qua hướng dẫn", "Skip Tour")) {
                    viewModel.skipWalkthrough()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(DesignTokens.secondaryText)

                Spacer()

                if stepIndex > 0 {
                    Button(viewModel.t("← Quay lại", "← Back")) {
                        viewModel.previousWalkthroughStep()
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    viewModel.nextWalkthroughStep()
                } label: {
                    Text(
                        isLastStep
                            ? viewModel.t("Bắt đầu dùng", "Start Using")
                            : viewModel.t("Tiếp theo →", "Next →")
                    )
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                    .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(DesignTokens.accent.opacity(0.55), lineWidth: 1.5)
        )
    }

    // MARK: - Keyboard Navigation (Esc / Left / Right / Return)

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard viewModel.isWalkthroughActive else { return false }
        guard event.window?.isKeyWindow == true, NSApp.modalWindow == nil else { return false }
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }

        switch event.keyCode {
        case 53: // Esc
            viewModel.skipWalkthrough()
            return true
        case 124, 36, 76: // Right arrow, Return, Enter
            viewModel.nextWalkthroughStep()
            return true
        case 123: // Left arrow
            viewModel.previousWalkthroughStep()
            return true
        default:
            return false
        }
    }

    // MARK: - 9 Hands-On Steps Content (VI / EN)

    private func stepContent(for index: Int) -> WalkthroughStepContent {
        switch index {
        case 0:
            return WalkthroughStepContent(
                index: 0,
                target: .topScanBar,
                tabTitle: viewModel.t("Thanh điều khiển chính", "Global Top Bar"),
                title: viewModel.t("Chọn Phạm vi & Quét lần đầu", "Choose Scope & Run First Scan"),
                steps: [
                    viewModel.t(
                        "Chọn phạm vi thời gian (30 ngày / 1 năm / Tất cả ảnh) hoặc bấm \"Mở thư mục ngoài...\" để quét ổ cứng di động.",
                        "Pick a date/album scope (30 Days / 1 Year / All Photos) or click \"Open Folder...\" for external drives."
                    ),
                    viewModel.t(
                        "Bấm \"Quét ngay\" để phân tích 100% offline trên Apple Silicon (từ lần sau mở lên sẽ nạp sẵn cache tức thì).",
                        "Click \"Scan Now\" to analyze 100% offline on Apple Silicon (subsequent launches restore instantly from cache)."
                    )
                ],
                proTip: viewModel.t(
                    "Mọi thao tác xóa đều chuyển an toàn vào Đã xóa gần đây (30 ngày) hoặc Thùng rác macOS.",
                    "Every deletion moves safely to Recently Deleted (30 days) or macOS Trash."
                )
            )

        case 1:
            return WalkthroughStepContent(
                index: 1,
                target: .librarySearch,
                tabTitle: viewModel.t("Thư viện", "Library"),
                title: viewModel.t("Tìm ảnh thông minh bằng chữ & số người", "Smart OCR, Scene & Face-Count Search"),
                steps: [
                    viewModel.t(
                        "Gõ \"2 người\", \"1 người\", \"biển\", \"cafe\" hoặc chữ trong ảnh (\"hoa don\", \"wifi\") vào ô tìm kiếm đang sáng.",
                        "Type \"2 people\", \"1 person\", \"beach\", \"coffee\" or Live Text OCR (\"receipt\", \"wifi\") into the highlighted bar."
                    ),
                    viewModel.t(
                        "Chuyển sang \"Chủ đề\" hoặc \"Người\" ở thanh trên để lọc nhanh toàn bộ thư viện.",
                        "Switch to \"Category\" or \"People\" above to browse filtered slices instantly."
                    ),
                    viewModel.t(
                        "Click chọn 0ms hoặc giữ Shift + Click để chọn hàng loạt rồi thêm vào Chọn ảnh & Video / Nén / Xóa.",
                        "Single-click with 0ms delay or Shift + Click ranges to batch-pick, compress, or clean."
                    )
                ],
                proTip: viewModel.t(
                    "Có thể kết hợp nhiều điều kiện chặt (AND), ví dụ gõ \"2 người biển\" để tìm đúng ảnh đôi ở biển.",
                    "Combine tokens with strict AND logic, e.g. \"2 people beach\" for couple beach shots."
                )
            )

        case 2:
            return WalkthroughStepContent(
                index: 2,
                target: .peopleFaceGrid,
                tabTitle: viewModel.t("Chọn People", "People Studio"),
                title: viewModel.t("Gom người chuẩn xác bằng 512-D ArcFace", "Precision 512-D ArcFace People Linking"),
                steps: [
                    viewModel.t(
                        "Bấm chọn thẻ khuôn mặt mẫu A ở cột trái để lọc tức thì toàn bộ ảnh khớp.",
                        "Click face seed A in the left rail to filter all matching photos immediately."
                    ),
                    viewModel.t(
                        "Nếu thiếu góc chụp/kiểu tóc khác, mở tab \"Tìm & Link ảnh bị hụt\" rồi bấm thêm mẫu B để gộp thành A + B.",
                        "If other angles or glasses were missed, open \"Find & Link Missed\" and click seed B to expand A + B."
                    ),
                    viewModel.t(
                        "Bấm X hoặc \"Loại người này\" để loại trừ người khác, đặt tên rồi bấm \"Lưu người này\".",
                        "Click X or \"Mark Other Person\" to exclude look-alikes, name the person, and save permanently."
                    )
                ],
                proTip: viewModel.t(
                    "Bật \"Ẩn mặt nhỏ / góc ảnh (PiP)\" để bỏ ảnh chụp màn hình gọi video mà vẫn giữ ảnh toàn thân đi biển.",
                    "Enable \"Hide Corner PiP Faces\" to filter tiny video-call corners while keeping full-body travel shots."
                )
            )

        case 3:
            return WalkthroughStepContent(
                index: 3,
                target: .visualSearchDropzone,
                tabTitle: viewModel.t("Tìm ảnh tương tự", "Visual Search"),
                title: viewModel.t("Tìm ngược ảnh tương tự trong < 0.1 giây", "Instant Reverse Visual Search (< 0.1s)"),
                steps: [
                    viewModel.t(
                        "Kéo thả bất kỳ ảnh nào từ Finder, Zalo hay trình duyệt vào khung sáng (hoặc bấm \"Chọn ảnh từ máy...\").",
                        "Drag and drop any image from Finder or browser into the highlighted dropzone (or click \"Choose Image...\")."
                    ),
                    viewModel.t(
                        "Hoặc chuột phải bất kỳ ảnh nào ở mọi tab trong app -> chọn \"Tìm ảnh tương tự\".",
                        "Or right-click any photo inside the app and pick \"Find Similar Photos\"."
                    ),
                    viewModel.t(
                        "Kéo thanh \"Ngưỡng giống tối thiểu\" (50% - 95%) để lọc kết quả tức thì từ cache SQLite.",
                        "Drag the similarity threshold slider (50% - 95%) to refine matches live from SQLite cache."
                    )
                ],
                proTip: viewModel.t(
                    "Rất tiện khi cần tìm bản gốc sắc nét của một ảnh đã bị nén gửi qua chat.",
                    "Ideal for locating the sharp original of a compressed photo sent over chat."
                )
            )

        case 4:
            return WalkthroughStepContent(
                index: 4,
                target: .storageBreakdown,
                tabTitle: viewModel.t("Dung lượng", "Storage Insights"),
                title: viewModel.t("Xem nhóm nào đang ngốn nhiều dung lượng nhất", "Spot Your Biggest Space Hogs"),
                steps: [
                    viewModel.t(
                        "Kiểm tra nhanh Video nặng, Live Photos, Screenshots, Ảnh trùng lặp, Ảnh mờ và RAW chiếm bao nhiêu GB.",
                        "Inspect how much space Heavy Videos, Live Photos, Screenshots, Duplicates, Blurry shots, and RAW take."
                    ),
                    viewModel.t(
                        "Bấm trực tiếp vào từng thanh nhóm đang sáng để nhảy thẳng sang tab xử lý tương ứng.",
                        "Click any highlighted category bar to jump directly to its cleanup or compression tab."
                    )
                ],
                proTip: viewModel.t(
                    "Cuộn xuống dưới cùng để xem Top 20 tệp nặng nhất kèm nút Xem lớn và Nén nhanh 1 bấm.",
                    "Scroll down for your Top 20 Largest Files with 1-click Preview and Compress buttons."
                )
            )

        case 5:
            return WalkthroughStepContent(
                index: 5,
                target: .junkNonPeopleBar,
                tabTitle: viewModel.t("Dọn rác", "Junk Cleaner"),
                title: viewModel.t("Dọn rác siêu nhanh mà không đụng ảnh người", "Fast Junk Cleanup Without Touching Portraits"),
                steps: [
                    viewModel.t(
                        "Bấm bộ lọc \"Không có người\" hoặc nút \"Chọn tất cả không phải người\" trên thanh sáng.",
                        "Click the \"No People\" filter or 1-click \"Select All Non-People\" in the highlighted toolbar."
                    ),
                    viewModel.t(
                        "Nếu có dải \"Album rỗng (0 ảnh)\" phía trên, bấm \"Dọn sạch album rỗng\" để dọn sạch vỏ album thừa.",
                        "If empty 0-photo albums appear above, click \"Clean Empty Albums\" to remove empty shells safely."
                    ),
                    viewModel.t(
                        "Bấm chuyển vào Đã xóa gần đây — bạn vẫn có 30 ngày để hoàn tác trong Apple Photos.",
                        "Move selected clutter to Recently Deleted — fully reversible for 30 days in Apple Photos."
                    )
                ],
                proTip: viewModel.t(
                    "Giữ Shift + Click để chọn nhanh cả dải ảnh rác liên tiếp và nhấn Space để xem lớn.",
                    "Use Shift + Click for fast range selection and press Space anytime to inspect full-res."
                )
            )

        case 6:
            return WalkthroughStepContent(
                index: 6,
                target: .similarControlsBar,
                tabTitle: viewModel.t("Ảnh tương tự", "Similar Picker"),
                title: viewModel.t("Lọc ảnh chụp liên tiếp & ảnh trùng chuẩn xác", "Review Burst Shots & Duplicates"),
                steps: [
                    viewModel.t(
                        "Chỉnh \"Độ giống\" (Chặt / Vừa / Rộng) và \"Gom trùng khác ngày\" ngay trên thanh đang sáng.",
                        "Adjust \"Match\" sensitivity (Tight / Medium / Wide) and \"Cross-day duplicates\" right here."
                    ),
                    viewModel.t(
                        "Chọn luật tự chấm ảnh đẹp (Auto-Mark) và giữ bật \"Gộp Yêu thích & Album\" để không mất dữ liệu từ bản trùng.",
                        "Pick an Auto-Mark rule and keep \"Merge Favorites & Albums\" ON so metadata transfers to the keeper."
                    ),
                    viewModel.t(
                        "Dùng \"Giữ cả nhóm\", gom vào \"Album Xem lại\" trước khi xóa, hoặc bấm phím 1-9 / Space / Enter ở chế độ Từng nhóm.",
                        "Use \"Keep Group\", stage into \"Review Album\" first, or use shortcuts 1-9 / Space / Enter in Focus mode."
                    )
                ],
                proTip: viewModel.t(
                    "Đổi Độ giống sẽ phân nhóm lại tức thì từ cache mà không cần quét lại thư viện.",
                    "Changing Match sensitivity re-clusters instantaneously from cache with zero rescanning."
                )
            )

        case 7:
            return WalkthroughStepContent(
                index: 7,
                target: .compressionControls,
                tabTitle: viewModel.t("Nén & Tiết kiệm", "Compression"),
                title: viewModel.t("Nén phần cứng & chuyển Live Photo sang ảnh tĩnh", "Hardware Compression & Live Photo Conversion"),
                steps: [
                    viewModel.t(
                        "Chọn mức \"Cân bằng (Khuyên dùng)\" cho ảnh HEIC / video H.265, hoặc lọc chip \"Live Photos\".",
                        "Pick \"Balanced (Recommended)\" for HEIC/H.265, or switch to the \"Live Photos\" filter chip."
                    ),
                    viewModel.t(
                        "Bấm \"Xem trước\" trên bất kỳ ảnh nào để kéo thanh trượt so sánh Trước/Sau và xem dung lượng thực tế.",
                        "Click \"Preview\" on any photo to drag the Before/After split slider and verify exact byte savings."
                    ),
                    viewModel.t(
                        "Bấm \"Nén & Thay thế an toàn\" hoặc \"Chuyển Live Photo -> Ảnh tĩnh HEIC\" — giữ nguyên ngày chụp/GPS/album.",
                        "Run \"Compress & Safe Replace\" or \"Convert Live Photo -> Static HEIC\" — dates, GPS, and albums stay intact."
                    )
                ],
                proTip: viewModel.t(
                    "Các tệp tiết kiệm dưới 15% tự động được bỏ qua; bản gốc luôn nằm an toàn trong Đã xóa gần đây 30 ngày.",
                    "Files saving under 15% are automatically skipped; originals stay safely in Recently Deleted for 30 days."
                )
            )

        default:
            return WalkthroughStepContent(
                index: 8,
                target: .storyAutoPickPanel,
                tabTitle: viewModel.t("Chọn ảnh & Video", "Story & Video"),
                title: viewModel.t("Tự chọn ảnh đẹp & dựng Video 1080p offline", "Auto-Pick Best Moments & 1080p Video Maker"),
                steps: [
                    viewModel.t(
                        "Chọn 1 người hoặc nhiều người chụp chung ở dải mặt đang sáng (hoặc để trống để lấy toàn thư viện).",
                        "Select one or multiple people in the highlighted strip (or leave empty for the whole library)."
                    ),
                    viewModel.t(
                        "Bấm \"Tự chọn ảnh đẹp\" — chế độ \"Kèm ảnh toàn thân/cảnh cùng chuyến đi\" sẽ giữ trọn cả ảnh đi biển/du lịch.",
                        "Click \"Auto-Pick Best\" — \"Include Same-Trip Full-Body/Scenic\" keeps full-body beach and travel shots."
                    ),
                    viewModel.t(
                        "Bấm \"Xáo trộn\" nếu muốn đảo thứ tự, rồi lưu Album Photos, xuất thư mục đánh số hoặc \"Tạo Video (.mp4 1080p)\".",
                        "Click \"Shuffle\" to randomize order, then save a Photos album, export numbered photos, or render 1080p MP4."
                    )
                ],
                proTip: viewModel.t(
                    "Bạn có thể mở lại hướng dẫn tương tác này bất cứ lúc nào ở nút \"Hướng dẫn sử dụng\" cuối thanh bên trái.",
                    "Reopen this interactive walkthrough anytime via \"User Guide\" at the bottom of the left sidebar."
                )
            )
        }
    }
}
