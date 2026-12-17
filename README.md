<p align="center">
  <img src="Resources/AppIcon-1024.png" alt="MacPhotosClean App Icon" width="120" height="120" />
</p>

<h1 align="center">MacPhotosClean</h1>

<p align="center">
  <strong>Fast, 100% offline native macOS Apple Photos cleaner, smart burst picker, hardware HEIC/H.265 compressor &amp; 1080p memory video studio.</strong>
</p>

<p align="center">
  Built with Swift 6 · SwiftUI · PhotoKit · Apple Vision · ImageIO · AVFoundation · SQLite3
</p>

---

## Overview (English)

**MacPhotosClean** is a lightweight, privacy-first native macOS desktop app designed to clean cluttered Apple Photos libraries, pick the sharpest eyes-open shot from burst/similar groups, organize photos offline by category and people, run instant reverse visual search (`< 0.1s`), safely compress oversized media with Apple Silicon hardware encoders, and export 1080p slideshow videos — **completely offline with zero cloud uploads and zero telemetry**.

### Key Features

| Module | What It Does |
|---|---|
| **Library Browser** | Smooth 60–120fps Apple Photos mini-browser with RAM `PHAsset` cache, thumbnail prefetching, offline **Category** filters (`People`, `Food`, `Travel & Nature`, `Pets`, `Documents & Text`, `Video`, `Other`), offline **People** face clustering with custom names, and `Shift + Click` range selection. |
| **Junk & Empty Album Cleaner** | Detects screenshots, blurry/dark/low-aesthetic shots, oversized videos (`≥ 50 MB` or `≥ 30s`), and empty `0`-photo user albums for 1-click cleanup. |
| **Similar Burst Picker** | Groups burst shots and optional cross-day duplicates (`Zalo`/`Messenger` re-saves). Deep portrait scoring evaluates AI aesthetics, face capture quality, face-region Laplacian sharpness, and **Eye Aspect Ratio (EAR)** to avoid closed-eyes frames. Supports both **All Groups** horizontal strips and keyboard-driven **Focus** mode (`1`–`9`, `Return`, `←/→`, `Space`). |
| **Instant Visual Search** | Drag & drop any image from disk or right-click any library photo to search thousands of cached Vision feature prints in `< 0.1s`. |
| **Safe Media Compression** | Hardware-accelerated **HEIC** photo & **HEVC/H.265** video compression with interactive Before/After preview. Automatically skips Live Photos (optional) and files saving `< 15%`, preserves EXIF/GPS/creation date/favorites/albums, then moves originals safely to *Recently Deleted (30 days)*. |
| **Story Picker & 1080p Video Maker** | Multi-person auto-picker (find couple/group photos via `All Selected` intersection or `Any Selected` union) using chronological time-stratified buckets, numbered folder export (`001_2025-02-14.jpg`), custom Photos album sync, and offline `1920×1080` Ken Burns + crossfade `.mp4` slideshow rendering with optional background audio fade-out. |

### Architecture

```mermaid
flowchart LR
    Photos["Apple Photos (PhotoKit)"] --> Loader["PhotoLibraryService\n(RAM PHAsset Cache + Max-8 Gate)"]
    Loader --> Stage1["Vision Stage 1 (299×299)\nFeaturePrint · Aesthetics · Classify · Faces"]
    Stage1 --> Cache["SQLite3 WAL Cache\n(Incremental · Instant Startup)"]
    Cache --> Cluster["Temporal Burst & Cross-Day\n+ Offline People Clustering"]
    Cluster --> Stage2["Vision Stage 2 (512×512 · Grouped Only)\nFace Quality · Face Sharpness · Eye EAR"]
    Stage2 --> UI["MacPhotosClean SwiftUI\n(60–120fps Native macOS)"]
    Photos --> Media["Hardware Media Engine\nHEIC/HEVC Compress & 1080p Video"]
```

### Requirements

- **macOS 15.0 (Sequoia)** or later (optimized for Apple Silicon)
- **Xcode / Swift 6.0+**

### Build & Run

```bash
# Build, validate Info.plist, bundle AppIcon.icns, and ad-hoc sign
bash Scripts/build-app.sh

# Launch the app
open build/MacPhotosClean.app
```

For a faster debug build:

```bash
bash Scripts/build-app.sh --debug
```

### Run Tests

```bash
swift test
```

### Privacy & Safety Guarantee

- **100% Offline**: All Apple Vision models, face clustering, SQLite caching, media compression, and video rendering run locally on your Mac. Zero network calls, zero analytics, zero telemetry.
- **Non-Destructive Deletion**: Every deletion exclusively uses Apple's official `PHAssetChangeRequest.deleteAssets` API, moving items to **Recently Deleted** in Apple Photos for 30 days.
- **Atomic Compression Replacement**: Compressed photos/videos are created with original metadata and album memberships *before* the original is moved to Recently Deleted.

---

## Tiếng Việt

**MacPhotosClean** là ứng dụng macOS native siêu nhẹ, chạy **100% offline** giúp dọn sạch thư viện Apple Photos, tự chọn ảnh đẹp nhất không nhắm mắt trong các nhóm chụp trùng, phân loại ảnh theo chủ đề/khuôn mặt, tìm ảnh tương tự tức thì (`< 0.1s`), nén ảnh/video bằng phần cứng Apple Silicon và dựng video kỷ niệm 1080p ngay trên máy Mac.

### Tính năng nổi bật

- **Thư viện ảnh (Apple Photos Mini)**: Cuộn mượt 60–120fps nhờ cache RAM `PHAsset` & prefetch thumbnail; lọc offline theo **Chủ đề** (`Người`, `Đồ ăn`, `Du lịch & Cảnh`, `Thú cưng`, `Tài liệu & Chữ`, `Video`, `Khác`) hoặc **Người** (gom cụm khuôn mặt offline + đặt tên tùy chỉnh), hỗ trợ `Shift + Click` chọn dải.
- **Dọn rác & Album rỗng**: Tự động phát hiện ảnh chụp màn hình, ảnh mờ/tối/điểm thẩm mỹ thấp, video nặng và các album rỗng (`0 ảnh`).
- **Chọn ảnh tương tự siêu tốc (2-Stage Vision Cascade)**:
  - Giai đoạn 1 (`299×299`): quét nhanh vân tay ảnh, thẩm mỹ, phân loại và khuôn mặt rồi lưu vào **SQLite WAL** để lần sau mở app là có kết quả tức thì.
  - Giai đoạn 2 (`512×512`, chỉ cho nhóm ảnh trùng): soi kỹ độ nét vùng mặt và **độ mở mắt (EAR)** để ưu tiên ảnh mặt nét, mở mắt.
  - Hai chế độ xem **Toàn bộ nhóm** (dải ngang cố định, giữ/bỏ xóa hàng loạt) và **Từng nhóm** (điều khiển bằng phím tắt `1`–`9`, `Enter`, `←/→`, `Space`), hỗ trợ **Gom trùng khác ngày**.
- **Tìm ảnh tương tự (`< 0.1s`)**: Kéo thả ảnh từ máy hoặc nhấp chuột phải vào bất kỳ ảnh nào để tìm các ảnh giống nhau gần như tức thì từ bộ nhớ đệm SQLite.
- **Nén & Tiết kiệm an toàn**: Nén ảnh sang **HEIC** và video sang **HEVC/H.265** bằng phần cứng, có xem trước Trước/Sau, tự bỏ qua Live Photo và file tiết kiệm `< 15%`, giữ nguyên ngày chụp/GPS/yêu thích/album trước khi chuyển bản gốc vào *Đã xóa gần đây (30 ngày)*.
- **Chọn ảnh & Dựng Video 1080p**: Chọn tự động theo nhiều khuôn mặt (*Chụp chung tất cả* hoặc *Bất kỳ người nào*) trải đều theo dòng thời gian, xuất thư mục đánh số (`001_2025-02-14.jpg`), đồng bộ vào Album Photos tùy chọn và xuất video `.mp4` `1920×1080` có hiệu ứng Ken Burns, chuyển cảnh mượt, hiển thị ngày chụp và nhạc nền fade-out.

### Cài đặt & Chạy thử

```bash
# Build bản release, đóng gói AppIcon.icns và ký ad-hoc
bash Scripts/build-app.sh

# Mở ứng dụng
open build/MacPhotosClean.app

# Chạy toàn bộ unit tests
swift test
```

### Cam kết an toàn & riêng tư

- **Hoàn toàn ngoại tuyến**: Không gửi ảnh ra ngoài, không máy chủ, không theo dõi người dùng.
- **Xóa an toàn 30 ngày**: Mọi thao tác xóa đều đi qua `PHAssetChangeRequest.deleteAssets` để chuyển vào **Đã xóa gần đây** của Apple Photos.
