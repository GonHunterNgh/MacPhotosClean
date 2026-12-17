import SwiftUI
@preconcurrency import AppKit
import MacPhotosCore

public struct PeopleLinkerView: View {
    @Bindable public var viewModel: AppViewModel

    @State private var rightSubTab: RightStageTab = .matched
    @State private var pendingDeleteGroup: SavedPersonGroup?

    private enum RightStageTab: String, CaseIterable, Identifiable {
        case matched
        case unmatched

        var id: String { rawValue }
    }

    private let candidateColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private let photoColumns = [
        GridItem(.adaptive(minimum: 165, maximum: 195), spacing: DesignTokens.gridSpacing)
    ]

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        HStack(spacing: 0) {
            leftFaceRail
                .frame(width: 344)

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(width: 1)

            rightMainStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(DesignTokens.canvasBackground)
        .task {
            await viewModel.loadFaceCandidatesIfNeeded()
        }
        .alert(
            "Xóa nhóm người đã lưu?",
            isPresented: Binding(
                get: { pendingDeleteGroup != nil },
                set: { if !$0 { pendingDeleteGroup = nil } }
            )
        ) {
            Button("Hủy", role: .cancel) {
                pendingDeleteGroup = nil
            }
            Button("Xóa nhóm", role: .destructive) {
                if let group = pendingDeleteGroup {
                    pendingDeleteGroup = nil
                    Task { await viewModel.deleteSavedPersonGroup(id: group.id) }
                }
            }
        } message: {
            Text(
                "Xóa nhóm \"\(pendingDeleteGroup?.name ?? "")\" khỏi danh sách đã lưu? Ảnh gốc trong Apple Photos không bị ảnh hưởng."
            )
        }
    }

    // MARK: - Left Column (Saved People + Large Face Candidate Cards)

    private var leftFaceRail: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chọn People")
                        .font(.headline)
                        .foregroundStyle(DesignTokens.primaryText)
                    Text(
                        viewModel.activePersonSeeds.isEmpty
                            ? "Bấm khuôn mặt A để lọc ngay"
                            : "Bấm thêm B, C để mở rộng nhóm"
                    )
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
                }
                Spacer()
                Button("Làm mới") {
                    Task { await viewModel.loadFaceCandidatesIfNeeded(forceReload: true) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isLoadingFaceCandidates)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !viewModel.savedPeople.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            StudioSectionHeader("Người đã lưu (\(viewModel.savedPeople.count))")
                            ForEach(viewModel.savedPeople) { group in
                                SavedPersonRailRow(
                                    group: group,
                                    isActive: viewModel.activePersonGroupID == group.id,
                                    viewModel: viewModel,
                                    onSelect: {
                                        rightSubTab = .matched
                                        Task { await viewModel.startPersonBuilder(fromSaved: group) }
                                    },
                                    onDelete: {
                                        pendingDeleteGroup = group
                                    }
                                )
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            StudioSectionHeader("Chọn khuôn mặt mẫu (A, B, C...)")
                            Spacer()
                            Text("\(viewModel.allFaceCandidates.count)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DesignTokens.secondaryText)
                                .tabularDigits()
                        }

                        if viewModel.isLoadingFaceCandidates && viewModel.allFaceCandidates.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Đang nạp danh sách khuôn mặt...")
                                    .font(.caption)
                                    .foregroundStyle(DesignTokens.secondaryText)
                            }
                            .padding(.vertical, 16)
                        } else if viewModel.allFaceCandidates.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Chưa có dữ liệu khuôn mặt trong bộ nhớ đệm.")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(DesignTokens.primaryText)
                                Text("Bấm \"Quét\" ở thanh trên để nhận diện khuôn mặt offline trên máy.")
                                    .font(.caption)
                                    .foregroundStyle(DesignTokens.secondaryText)
                                if !viewModel.isScanning {
                                    Button("Quét ngay") {
                                        viewModel.startScan()
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
                            .overlay(
                                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                                    .stroke(DesignTokens.hairline, lineWidth: 1)
                            )
                        } else {
                            let linkedSeedIDs = Set(viewModel.activePersonSeeds.map(\.id))
                            let hasActiveGroup = !viewModel.activePersonSeeds.isEmpty

                            LazyVGrid(columns: candidateColumns, spacing: 10) {
                                ForEach(viewModel.allFaceCandidates) { card in
                                    let isLinked = linkedSeedIDs.contains(card.seed.id)
                                    FaceCandidateGridCell(
                                        card: card,
                                        isLinked: isLinked,
                                        hasActiveGroup: hasActiveGroup,
                                        viewModel: viewModel
                                    ) {
                                        if !hasActiveGroup {
                                            rightSubTab = .matched
                                            let suggestedName = card.sourceClusterID != nil ? card.displayLabel : ""
                                            Task {
                                                await viewModel.startPersonBuilder(
                                                    with: card.seed,
                                                    initialName: suggestedName
                                                )
                                            }
                                        } else if !isLinked {
                                            Task { await viewModel.linkSeedToActivePerson(card.seed) }
                                        }
                                    }
                                    .equatable()
                                }
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .background(DesignTokens.sidebarBackground)
    }

    // MARK: - Right Main Stage

    private var rightMainStage: some View {
        VStack(spacing: 0) {
            if viewModel.activePersonSeeds.isEmpty {
                emptyStageGuide
            } else {
                activeGroupHeaderBar
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)

                linkedSeedsAndThresholdBar
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)

                stageSubTabBar
                Rectangle()
                    .fill(DesignTokens.hairline)
                    .frame(height: 1)

                switch rightSubTab {
                case .matched:
                    matchedPhotosGrid
                case .unmatched:
                    unmatchedPhotosGrid
                }
            }
        }
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Active Group Header Bar

    private var activeGroupHeaderBar: some View {
        HStack(spacing: 12) {
            TextField("Đặt tên người (VD: Bạn gái, Mình...)", text: $viewModel.activePersonName)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 200, maxWidth: 280)
                .onSubmit {
                    Task { await viewModel.saveActivePersonGroup() }
                }

            StudioBadge(
                "Đang khớp \(viewModel.activePersonMatches.count) ảnh từ \(viewModel.activePersonSeeds.count) mẫu mặt",
                tint: DesignTokens.accent
            )

            Spacer()

            Button("Tạo nhóm mới") {
                rightSubTab = .matched
                viewModel.startNewPersonBuilder()
            }
            .buttonStyle(.bordered)

            Button("Đưa sang Chọn ảnh & Video") {
                viewModel.sendActivePersonMatchesToStoryPicker()
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.activePersonMatches.isEmpty)

            Button {
                Task { await viewModel.saveActivePersonGroup() }
            } label: {
                Text("Lưu người này")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.controlRadius))
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.activePersonSeeds.isEmpty)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 11)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Linked Seeds Strip (A + B + C) & Precision Slider

    private var linkedSeedsAndThresholdBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                StudioSectionHeader("Chuỗi mẫu mặt đã liên kết (A + B + C)")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(viewModel.activePersonSeeds.enumerated()), id: \.element.id) { index, seed in
                            if index > 0 {
                                Text("+")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(DesignTokens.accent)
                            }
                            LinkedSeedThumbCard(
                                label: seedLetter(for: index),
                                seed: seed,
                                viewModel: viewModel
                            ) {
                                Task { await viewModel.removeSeedFromActivePerson(seed) }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(DesignTokens.hairline)
                .frame(width: 1, height: 64)

            // Live precision slider (< 0.08s)
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Độ chặt khớp mặt:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                    StudioBadge(String(format: "%.2f", viewModel.activePersonThreshold), tint: DesignTokens.accent)
                }

                HStack(spacing: 8) {
                    Text("Rất chặt")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.tertiaryText)
                    Slider(
                        value: Binding(
                            get: { Double(viewModel.activePersonThreshold) },
                            set: { newVal in
                                Task { await viewModel.updateActivePersonThreshold(Float(newVal)) }
                            }
                        ),
                        in: 0.28...0.54,
                        step: 0.01
                    )
                    .frame(width: 164)
                    Text("Rộng")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.tertiaryText)
                }

                if viewModel.isMatchingPeople {
                    Text("Đang khớp khuôn mặt...")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.secondaryText)
                } else {
                    Text("Bấm mẫu mặt ở cột trái hoặc tab Ảnh bị hụt để nối thêm")
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.tertiaryText)
                }
            }
            .frame(width: 268)
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 10)
        .background(DesignTokens.panelBackground)
    }

    // MARK: - Sub-Tab Switcher

    private var stageSubTabBar: some View {
        HStack(spacing: 8) {
            QuietFilterChip(
                title: "Ảnh đã gom",
                count: viewModel.activePersonMatches.count,
                isSelected: rightSubTab == .matched
            ) {
                rightSubTab = .matched
            }

            QuietFilterChip(
                title: "Tìm & Link ảnh bị hụt",
                count: viewModel.unmatchedPhotosWithFaces.count,
                isSelected: rightSubTab == .unmatched
            ) {
                rightSubTab = .unmatched
            }

            Spacer()

            if rightSubTab == .matched {
                Text("Double-click xem lớn · Bấm dấu X trên ảnh sai để loại vĩnh viễn khỏi nhóm")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
            } else {
                Text("Bấm vào ảnh bị hụt để liên kết khuôn mặt mới và tự động kéo thêm ảnh cùng góc chụp")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
        }
        .padding(.horizontal, DesignTokens.barHorizontalPadding)
        .padding(.vertical, 9)
        .background(DesignTokens.canvasBackground)
    }

    // MARK: - Matched Photos Grid

    @ViewBuilder
    private var matchedPhotosGrid: some View {
        if viewModel.activePersonMatches.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Text("Chưa tìm thấy ảnh khớp ở độ chặt \(String(format: "%.2f", viewModel.activePersonThreshold))")
                    .font(.headline)
                    .foregroundStyle(DesignTokens.primaryText)
                Text("Kéo thanh Độ chặt khớp mặt sang phải một chút hoặc chuyển sang tab \"Tìm & Link ảnh bị hụt\" để bổ sung mẫu mặt.")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: photoColumns, spacing: DesignTokens.gridSpacing) {
                    ForEach(viewModel.activePersonMatches) { match in
                        MatchedPersonPhotoCell(
                            match: match,
                            inPicked: viewModel.isInCurated(match.photo.id),
                            viewModel: viewModel
                        )
                        .equatable()
                    }
                }
                .padding(DesignTokens.barHorizontalPadding)
            }
        }
    }

    // MARK: - Unmatched Photos With Faces Grid

    @ViewBuilder
    private var unmatchedPhotosGrid: some View {
        if viewModel.unmatchedPhotosWithFaces.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Text("Đã gom hết ảnh có khuôn mặt trong phạm vi hiện tại")
                    .font(.headline)
                    .foregroundStyle(DesignTokens.primaryText)
                Text("Không còn ảnh nào có khuôn mặt nằm ngoài nhóm này.")
                    .font(.callout)
                    .foregroundStyle(DesignTokens.secondaryText)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: photoColumns, spacing: DesignTokens.gridSpacing) {
                    ForEach(viewModel.unmatchedPhotosWithFaces) { photo in
                        UnmatchedFacePhotoCell(
                            photo: photo,
                            viewModel: viewModel
                        )
                        .equatable()
                    }
                }
                .padding(DesignTokens.barHorizontalPadding)
            }
        }
    }

    // MARK: - Empty Stage Guide

    private var emptyStageGuide: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Liên kết khuôn mặt chính xác theo từng bước")
                .font(.title2.weight(.bold))
                .foregroundStyle(DesignTokens.primaryText)
            Text("Gom trọn bộ ảnh của một người kể cả khi đổi kiểu tóc, góc nghiêng hay ánh sáng mà không bao giờ bị lẫn người khác.")
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)

            HStack(spacing: 12) {
                guideStepCard(
                    step: "Bước 1",
                    title: "Chọn khuôn mặt mẫu A",
                    detail: "Bấm vào 1 thẻ khuôn mặt lớn ở cột bên trái để lọc tức thì các ảnh trùng khớp."
                )
                guideStepCard(
                    step: "Bước 2",
                    title: "Link thêm B, C bị hụt",
                    detail: "Chọn thêm thẻ mặt khác ở cột trái hoặc mở tab Tìm & Link ảnh bị hụt để nhóm A nở thành A + B + C."
                )
                guideStepCard(
                    step: "Bước 3",
                    title: "Loại ảnh sai & Lưu",
                    detail: "Bấm X loại ảnh nhầm (nếu có), đặt tên và bấm Lưu người này để dùng trong Thư viện & Video."
                )
            }
            .frame(maxWidth: 680)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func guideStepCard(step: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            StudioBadge(step, tint: DesignTokens.accent)
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(DesignTokens.primaryText)
            Text(detail)
                .font(.caption)
                .foregroundStyle(DesignTokens.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(DesignTokens.hairline, lineWidth: 1)
        )
    }

    private func seedLetter(for index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        if index < letters.count {
            return String(letters[index])
        }
        return "M\(index + 1)"
    }
}

// MARK: - Saved Person Rail Row

private struct SavedPersonRailRow: View {
    let group: SavedPersonGroup
    let isActive: Bool
    let viewModel: AppViewModel
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var faceImage: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(DesignTokens.canvasBackground)
                            .frame(width: 64, height: 64)
                        if let faceImage {
                            Image(nsImage: faceImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            Text(String(group.name.prefix(1)).uppercased())
                                .font(.title3.weight(.bold))
                                .foregroundStyle(DesignTokens.secondaryText)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isActive ? DesignTokens.accent : DesignTokens.hairline, lineWidth: isActive ? 2 : 1)
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(DesignTokens.primaryText)
                            .lineLimit(1)
                        Text("\(group.seedFaces.count) mẫu mặt · \(group.matchedAssetIDs.count) ảnh")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .tabularDigits()
                        if isActive {
                            StudioBadge("Đang chỉnh sửa", tint: DesignTokens.accent, filled: true)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .padding(6)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Xóa nhóm người này")
        }
        .padding(8)
        .background(DesignTokens.cardSurface, in: RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                .stroke(isActive ? DesignTokens.accent : DesignTokens.hairline, lineWidth: isActive ? 2 : 1)
        )
        .task(id: group.seedFaces.first?.id ?? group.id) {
            guard let firstSeed = group.seedFaces.first else { return }
            faceImage = await viewModel.faceThumbnail(
                for: firstSeed.assetID,
                faceBox: firstSeed.cgRect,
                targetSize: CGSize(width: 220, height: 220)
            )
        }
    }
}

// MARK: - Large 104x104+ Face Candidate Grid Cell (Equatable, Zero Shadow)

private struct FaceCandidateGridCell: View, Equatable {
    let card: FaceCandidateCard
    let isLinked: Bool
    let hasActiveGroup: Bool
    let viewModel: AppViewModel
    let onTap: () -> Void

    @State private var faceImage: NSImage?

    nonisolated static func == (lhs: FaceCandidateGridCell, rhs: FaceCandidateGridCell) -> Bool {
        lhs.card == rhs.card
            && lhs.isLinked == rhs.isLinked
            && lhs.hasActiveGroup == rhs.hasActiveGroup
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        DesignTokens.canvasBackground
                        if let faceImage {
                            Image(nsImage: faceImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112)
                                .clipped()
                        } else {
                            Text(String(card.displayLabel.prefix(1)).uppercased())
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(DesignTokens.tertiaryText)
                        }
                    }
                    .frame(height: 112)
                    .frame(maxWidth: .infinity)
                    .clipped()

                    if isLinked {
                        StudioBadge("Đã liên kết", tint: DesignTokens.keep, filled: true)
                            .padding(6)
                    } else if card.photoCount > 1 {
                        Text("\(card.photoCount) ảnh")
                            .font(.caption2.weight(.semibold))
                            .tabularDigits()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(card.displayLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .lineLimit(1)

                    if isLinked {
                        Text("Đang nằm trong nhóm")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DesignTokens.keep)
                            .lineLimit(1)
                    } else if hasActiveGroup {
                        Text("+ Link vào nhóm")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DesignTokens.accent)
                            .lineLimit(1)
                    } else {
                        Text("Chọn làm mẫu A")
                            .font(.caption2)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DesignTokens.cardSurface)
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cardRadius)
                    .stroke(
                        isLinked ? DesignTokens.keep : DesignTokens.hairline,
                        lineWidth: isLinked ? 2 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: card.seed.id) {
            faceImage = await viewModel.faceThumbnail(
                for: card.seed.assetID,
                faceBox: card.seed.cgRect,
                targetSize: CGSize(width: 220, height: 220)
            )
        }
    }
}

// MARK: - Linked Seed Card (68x68 Face Thumbnail + Unlink)

private struct LinkedSeedThumbCard: View {
    let label: String
    let seed: FaceSeed
    let viewModel: AppViewModel
    let onRemove: () -> Void

    @State private var faceImage: NSImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(DesignTokens.cardSurface)
                    .frame(width: 68, height: 68)

                if let faceImage {
                    Image(nsImage: faceImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 68, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Text(label)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(DesignTokens.accent, in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.white)
                    .padding(4)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(DesignTokens.accent, lineWidth: 1.5)
            )

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .padding(4)
                    .background(.black.opacity(0.75), in: Circle())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(4)
            .help("Bỏ mẫu mặt \(label)")
        }
        .task(id: seed.id) {
            faceImage = await viewModel.faceThumbnail(
                for: seed.assetID,
                faceBox: seed.cgRect,
                targetSize: CGSize(width: 180, height: 180)
            )
        }
    }
}

// MARK: - Matched Person Photo Cell (Isolated Equatable, Zero Shadow)

private struct MatchedPersonPhotoCell: View, Equatable {
    let match: VisualSearchMatch
    let inPicked: Bool
    let viewModel: AppViewModel

    nonisolated static func == (lhs: MatchedPersonPhotoCell, rhs: MatchedPersonPhotoCell) -> Bool {
        lhs.match == rhs.match && lhs.inPicked == rhs.inPicked
    }

    private var badgeTint: Color {
        if match.similarityPercent >= 80 {
            return DesignTokens.keep
        } else if match.similarityPercent >= 65 {
            return DesignTokens.accent
        } else {
            return DesignTokens.warning
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                PhotoThumbnailView(
                    assetID: match.photo.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 158)
                .frame(maxWidth: .infinity)
                .clipped()

                HStack(alignment: .top) {
                    Text("\(match.similarityPercent)%")
                        .font(.caption2.weight(.semibold))
                        .tabularDigits()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeTint.opacity(0.92), in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                        .foregroundStyle(.white)

                    Spacer()

                    Button {
                        Task { await viewModel.excludePhotoFromActivePerson(assetID: match.photo.id) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .padding(5)
                            .background(DesignTokens.destructive.opacity(0.92), in: Circle())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .help("Loại ảnh sai khỏi nhóm")
                }
                .padding(7)

                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            viewModel.toggleStoryPick(photoID: match.photo.id)
                        } label: {
                            Image(systemName: inPicked ? "heart.fill" : "heart")
                                .font(.caption2.weight(.semibold))
                                .padding(5)
                                .background(.black.opacity(0.65), in: Circle())
                                .foregroundStyle(inPicked ? DesignTokens.favorite : .white)
                        }
                        .buttonStyle(.plain)
                        .help(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video")
                    }
                    .padding(7)
                }
            }

            HStack {
                Text(Formatters.dateOnly(match.photo.creationDate))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
                Spacer()
                Button("Loại khỏi nhóm") {
                    Task { await viewModel.excludePhotoFromActivePerson(assetID: match.photo.id) }
                }
                .buttonStyle(.plain)
                .font(.caption2.weight(.medium))
                .foregroundStyle(DesignTokens.destructive)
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
        .onTapGesture(count: 2) {
            viewModel.previewPhoto = match.photo
        }
        .contextMenu {
            Button("Xem lớn") {
                viewModel.previewPhoto = match.photo
            }
            Button(inPicked ? "Bỏ khỏi Chọn ảnh & Video" : "Thêm vào Chọn ảnh & Video") {
                viewModel.toggleStoryPick(photoID: match.photo.id)
            }
            Divider()
            Button("Loại khỏi nhóm", role: .destructive) {
                Task { await viewModel.excludePhotoFromActivePerson(assetID: match.photo.id) }
            }
        }
    }
}

// MARK: - Unmatched Photo With Face Cell (Click to Link New Seed B)

private struct UnmatchedFacePhotoCell: View, Equatable {
    let photo: PhotoItem
    let viewModel: AppViewModel

    nonisolated static func == (lhs: UnmatchedFacePhotoCell, rhs: UnmatchedFacePhotoCell) -> Bool {
        lhs.photo == rhs.photo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                PhotoThumbnailView(
                    assetID: photo.id,
                    targetSize: DesignTokens.thumbnailTargetSize,
                    contentMode: .fill,
                    viewModel: viewModel
                )
                .frame(height: 158)
                .frame(maxWidth: .infinity)
                .clipped()

                Text("+ Link mẫu mới")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignTokens.accentGradient, in: RoundedRectangle(cornerRadius: DesignTokens.tagRadius))
                    .foregroundStyle(.white)
                    .padding(7)
            }

            HStack {
                Text(Formatters.dateOnly(photo.creationDate))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .tabularDigits()
                Spacer()
                Text("Bấm để gom")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DesignTokens.accent)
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
        .onTapGesture(count: 2) {
            viewModel.previewPhoto = photo
        }
        .onTapGesture(count: 1) {
            Task { await viewModel.linkPhotoToActivePerson(assetID: photo.id) }
        }
        .contextMenu {
            Button("Liên kết vào nhóm đang chọn") {
                Task { await viewModel.linkPhotoToActivePerson(assetID: photo.id) }
            }
            Button("Xem lớn") {
                viewModel.previewPhoto = photo
            }
        }
    }
}
