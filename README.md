<p align="center">
  <img src="Resources/AppIcon-1024.png" alt="MacPhotosClean App Icon" width="120" height="120" />
</p>

<h1 align="center">MacPhotosClean</h1>

<p align="center">
  <strong>Fast, 100% offline native macOS Apple Photos &amp; Folder cleaner, 512-D CoreML People Linker, OCR &amp; semantic search, hardware HEIC/HEVC compressor &amp; 1080p video studio.</strong>
</p>

<p align="center">
  Built with Swift 6 · SwiftUI · PhotoKit · Apple Vision · CoreML (Apple Neural Engine) · ImageIO · AVFoundation · SQLite3
</p>

---

## Overview (English)

**MacPhotosClean** is a lightweight, privacy-first native macOS desktop app built to declutter Apple Photos libraries and external folders/drives, pick the sharpest eyes-open shot from burst/similar groups, organize people offline with a **512-D CoreML ArcFace model on Apple Neural Engine**, search text &amp; scenes offline (Vietnamese + English), inspect storage hotspots, safely compress oversized photos/videos/Live Photos with Apple Silicon hardware encoders, and export 1080p slideshow videos — **completely offline with zero cloud uploads and zero telemetry**.

### Key Features

| Module | What It Does |
|---|---|
| **Library Browser &amp; External Folders** | Smooth 60–120fps Apple Photos mini-browser (RAM `PHAsset` cache + bounded concurrency + thumbnail prefetch) **plus External Folder / Drive scanning** (`FolderScannerService`, reversible deletion to macOS Trash). Includes offline **Category** filters, live `PHPhotoLibraryChangeObserver` delta sync, and `Shift + Click` range selection. |
| **Offline OCR Live Text &amp; VI↔EN Semantic Search** | Indexes text inside screenshots, receipts, and documents with Apple Vision `VNRecognizeTextRequest` (`vi-VN`, `en-US`) plus Vision classification labels with accent-insensitive VI↔EN synonyms (*biển/beach, cafe/coffee, hóa đơn/receipt, núi/mountain...*). Supports an **opt-in MobileCLIP CoreML slot** (`~/Library/Application Support/MacPhotosClean/Models/MobileCLIP*.mlmodelc`) without bloating the `<20 MB` app bundle. |
| **512-D CoreML People Linker Studio** | Powered by offline **ArcFace MobileFaceNet (512-D)** (`InsightFace w600k_mbf`, 6.6 MB Float16 on Apple Neural Engine) with 5-point similarity face alignment, Two-Pass L2-Normalized Centroid Clustering with Hard Co-Occurrence Block, interactive multi-seed linking (`A → A+B → A+B+C`), Contrastive Hard-Negative rejection, and corner-only PiP filtering that preserves full-body beach/travel shots. |
| **Junk &amp; Empty Album Cleaner** | Detects screenshots, blurry/dark/low-aesthetic shots, oversized videos (`≥ 50 MB` or `≥ 30s`), and empty `0`-photo user albums. Includes a `Non-People` filter &amp; 1-click *Select All Non-People Junk* for rapid cleanup. |
| **Similar Burst Picker + Auto-Mark Rules** | Groups burst shots and optional cross-day duplicates (`Zalo`/`Messenger` re-saves). Deep portrait scoring evaluates AI aesthetics, face capture quality, face-region Laplacian sharpness, and **Eye Aspect Ratio (EAR)**. Supports **Auto-Mark Rules** (*Best Quality*, *Highest Resolution*, *Prefer Favorites*, *Prefer RAW > JPEG*, *Newest*, *Oldest*), automatic **Favorite &amp; Album metadata merge** onto kept winners before deletion, and a safe **Review Album** staging workflow (`MacPhotosClean - Review`). |
| **Storage Insights Dashboard** | Instant breakdown across Videos, Live Photos, Duplicates, Screenshots, Blurry/Low-Quality, and RAW photos, plus **Top 20 Heaviest Files** with 1-click preview or compress. |
| **Safe Media Compression &amp; Live Photo → Static HEIC** | Hardware-accelerated **HEIC** photo &amp; **HEVC/H.265** video compression with interactive Before/After split preview, plus dedicated **Live Photo → Static HEIC** conversion to reclaim 2–4× `.mov` overhead. Automatically skips files saving `< 15%`, preserves EXIF/GPS/creation date/favorites/albums, and batches original removal into *Recently Deleted (30 days)*. |
| **Story Picker &amp; 1080p Video Maker** | Multi-person chronological auto-picker (`All Selected` intersection or `Any Selected` union) with optional ±4h **Same-Trip Companion Recovery**, shuffle &amp; ordering modes, numbered folder export (`001_2025-02-14.jpg`), custom Photos album sync, and offline `1920×1080` Ken Burns + crossfade `.mp4` rendering with background audio fade-out. |
| **Bilingual UI (VI / EN)** | Instant in-app `VI | EN` switcher in the sidebar footer, high-contrast adaptive Light &amp; Dark macOS Studio UI. |

### Architecture

```mermaid
flowchart LR
    Photos["Apple Photos (PhotoKit)\n+ Live Change Observer"] --> Loader["PhotoLibraryService\n(RAM PHAsset Cache + Max-8 Gate)"]
    Folder["External Folders / Drives"] --> FScan["FolderScannerService\n(Reversible macOS Trash)"]
    Loader --> Stage1["Vision Stage 1 (299px + 640px Faces)\nFeaturePrint · Aesthetics · Classify · OCR · ArcFace 512-D"]
    FScan --> Stage1
    Stage1 --> Cache["SQLite3 WAL Cache (v8)\n(In-Memory Memo · Instant Startup)"]
    Cache --> Cluster["Anchor Burst & Cross-Day\n+ 512-D Centroid People Clustering"]
    Cluster --> Stage2["Vision Stage 2 (512px · Grouped Only)\nFace Quality · Face Sharpness · Eye EAR"]
    Stage2 --> UI["MacPhotosClean SwiftUI\n(60–120fps Bilingual Studio UI)"]
    Photos --> Media["Hardware Media Engine\nHEIC/HEVC · Live→Static · 1080p Video"]
```

### Requirements

- **macOS 15.0 (Sequoia)** or later (optimized for Apple Silicon / Neural Engine)
- **Xcode / Swift 6.0+**

### Build, DMG Packaging &amp; Homebrew

```bash
# 1. Build release app bundle (validates Info.plist, bundles AppIcon.icns & FaceIdentity.mlmodelc, ad-hoc signs)
bash Scripts/build-app.sh
open build/MacPhotosClean.app

# 2. Package drag-to-Applications DMG installer
bash Scripts/build-dmg.sh

# 3. Run full test suite
swift test
```

Homebrew Cask template is included at [`Casks/macphotosclean.rb`](Casks/macphotosclean.rb):

```bash
brew install --cask Casks/macphotosclean.rb
```

### Optional MobileCLIP Semantic Model

To keep the installer compact (`< 20 MB`), MacPhotosClean ships with built-in Apple Vision labels + VI↔EN synonym search and OCR Live Text out of the box. Power users can optionally drop any compiled CoreML `MobileCLIP*.mlmodelc` model into:

```text
~/Library/Application Support/MacPhotosClean/Models/
```

### Privacy, Safety &amp; Attribution

- **100% Offline**: All Apple Vision requests, 512-D CoreML face recognition, OCR, SQLite caching, hardware compression, and 1080p video rendering run locally on your Mac. Zero servers, zero telemetry.
- **Reversible Deletion**: Apple Photos deletions exclusively use `PHAssetChangeRequest.deleteAssets` (**Recently Deleted — 30 days**). External folder deletions exclusively use `FileManager.trashItem` (**macOS Trash**).
- **Model Attribution**: Offline 512-D face recognition uses **InsightFace `w600k_mbf` (MobileFaceNet trained on WebFace600K)** converted to CoreML Float16 via [`Scripts/build-face-model.py`](Scripts/build-face-model.py).

---

## Tiếng Việt

**MacPhotosClean** là ứng dụng macOS native chạy **100% offline** giúp dọn sạch thư viện Apple Photos &amp; thư mục ngoài, tự chọn ảnh đẹp nhất không nhắm mắt trong các nhóm chụp trùng, gom khuôn mặt chuẩn xác bằng **CoreML ArcFace 512-D trên Apple Neural Engine**, tìm ảnh bằng chữ OCR &amp; ngữ nghĩa tiếng Việt/Anh, thống kê dung lượng, nén ảnh/video/Live Photo bằng phần cứng Apple Silicon và dựng video kỷ niệm 1080p ngay trên máy Mac.

### Tính năng nổi bật

- **Thư viện ảnh &amp; Quét thư mục ngoài**: Cuộn mượt 60–120fps, hỗ trợ mở trực tiếp thư mục / ổ cứng di động (xóa đưa vào Thùng rác macOS hoàn tác được), tự đồng bộ delta khi Apple Photos thay đổi (`PHPhotoLibraryChangeObserver`).
- **Tìm kiếm OCR Live Text &amp; Ngữ nghĩa VI↔EN**: Tự đọc chữ trên ảnh chụp màn hình, hóa đơn, tài liệu bằng `VNRecognizeTextRequest` và tìm kiếm không dấu (*hóa đơn*, *biển*, *cafe*, *hoàng hôn*, tên người...). Có khe cắm tùy chọn cho **MobileCLIP CoreML** tại `~/Library/Application Support/MacPhotosClean/Models/` không làm nặng bộ cài.
- **Chọn People bằng CoreML ArcFace 512-D (Apple Neural Engine)**: Căn chỉnh khuôn mặt 5 điểm chuẩn ArcFace, gom cụm Centroid 2 vòng có khóa chống gộp nhầm ảnh chụp chung, hỗ trợ liên kết tương tác nhiều mẫu mặt (`A → A+B → A+B+C`), học loại trừ Hard-Negative và lọc mặt nhỏ góc ảnh (PiP) mà vẫn giữ trọn ảnh toàn thân đi biển/du lịch.
- **Dọn rác, Album rỗng &amp; Phân tích Dung lượng**: Lọc riêng *Không có người* để dọn rác trong 1 chạm, dọn album rỗng `0 ảnh`, xem bảng **Dung lượng** (Video, Live Photos, Trùng lặp, Screenshot, Ảnh mờ, RAW + Top 20 file nặng nhất).
- **Chọn ảnh trùng thông minh**: Hỗ trợ **Quy tắc tự chọn** (*Đẹp nhất*, *Độ phân giải cao*, *Ưu tiên Yêu thích*, *Ưu tiên RAW*, *Mới nhất*, *Cũ nhất*), tự động **gộp Yêu thích &amp; Album** từ bản trùng sang bản giữ lại, và tùy chọn **Gom vào Album Xem lại** (`MacPhotosClean - Review`) trước khi xóa.
- **Nén phần cứng &amp; Chuyển Live Photo → Ảnh tĩnh HEIC**: Nén HEIC / HEVC (H.265) kèm xem trước Trước/Sau, chuyển Live Photo sang ảnh tĩnh HEIC giải phóng 2–4× dung lượng clip `.mov`, tự bỏ qua file tiết kiệm `< 15%`, giữ nguyên ngày chụp/GPS/album rồi chuyển bản gốc vào *Đã xóa gần đây (30 ngày)*.
- **Chọn ảnh &amp; Dựng Video 1080p + Giao diện song ngữ VI | EN**: Tự chọn ảnh theo nhiều khuôn mặt kèm ảnh cùng chuyến đi (±4 giờ), xáo trộn thứ tự, xuất thư mục đánh số và dựng video `.mp4` 1080p Ken Burns có nhạc nền fade-out.

### Cài đặt &amp; Chạy thử

```bash
# Build bản release (.app)
bash Scripts/build-app.sh
open build/MacPhotosClean.app

# Đóng gói bộ cài .dmg
bash Scripts/build-dmg.sh

# Chạy toàn bộ unit tests
swift test
```
