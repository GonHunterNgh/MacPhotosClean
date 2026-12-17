# NuoiEmCleaner

Ứng dụng macOS native viết bằng SwiftUI, PhotoKit, Apple Vision, ImageIO, AVFoundation và SQLite3 giúp dọn ảnh rác, chọn ảnh đẹp từ các nhóm chụp trùng, phân loại thư viện theo chủ đề/khuôn mặt, tìm ảnh tương tự tức thì và nén ảnh/video tiết kiệm dung lượng một cách an toàn.

## Tính năng chính

- **Thư viện (Apple Photos Mini)**: Duyệt ảnh 60–120fps với cache RAM `PHAsset`, lọc theo **Chủ đề** (`Người`, `Đồ ăn`, `Du lịch & Cảnh`, `Thú cưng`, `Tài liệu & Chữ`, `Video`, `Khác`) hoặc **Người** (gom cụm khuôn mặt offline + đặt tên tùy chỉnh), hỗ trợ `Shift + Click` chọn dải và menu chuột phải.
- **Dọn rác & Album rỗng**: Tự động phát hiện ảnh chụp màn hình, ảnh mờ/tối/điểm thẩm mỹ thấp, video nặng và các album rỗng (`0 ảnh`) để dọn sạch an toàn.
- **Chọn ảnh tương tự siêu tốc (2-Stage Vision Cascade)**:
  - Giai đoạn 1 (`299×299`): quét nhanh vân tay ảnh, thẩm mỹ, phân loại và khuôn mặt.
  - Giai đoạn 2 (`512×512`, chỉ cho nhóm trùng): soi kỹ độ nét khuôn mặt và **độ mở mắt (EAR)** để tự đề xuất ảnh đẹp nhất, tránh ảnh nhắm mắt.
  - Hỗ trợ chế độ **Toàn bộ nhóm** (dải ngang cố định, giữ/bỏ xóa hàng loạt) và **Từng nhóm** (phím tắt `1`–`9`, `Enter`, `H`, `←/→`, `Space`), kèm tùy chọn **Gom trùng khác ngày**.
- **Tìm ảnh tương tự (`< 0.1s`)**: Kéo thả ảnh từ máy hoặc chọn ảnh trong thư viện để tìm ảnh tương tự ngay lập tức từ bộ nhớ đệm SQLite.
- **Nén & Tiết kiệm an toàn**: Nén ảnh sang **HEIC** và video sang **HEVC/H.265** bằng phần cứng Apple Silicon, có xem trước Trước/Sau, tự bỏ qua Live Photo và file tiết kiệm `< 15%`, giữ nguyên ngày chụp/GPS/yêu thích/album rồi mới chuyển bản gốc vào *Đã xóa gần đây (30 ngày)*.
- **Album `QuaTangEm` & Cache SQLite tăng dần**: Lưu nhanh ảnh đẹp, xuất ảnh gốc ra thư mục và tự động nạp lại kết quả từ SQLite (`~/Library/Application Support/NuoiEmCleaner/analysis-cache.sqlite`) mà không cần quét lại ảnh cũ.

> **An toàn tuyệt đối**: Mọi thao tác xóa đều đi qua `PHAssetChangeRequest.deleteAssets` để chuyển vào **Đã xóa gần đây (30 ngày)** của Apple Photos, có thể hoàn tác bất cứ lúc nào.

## Yêu cầu hệ thống

- macOS 15.0 (Sequoia) trở lên (tối ưu cho Apple Silicon)
- Xcode / Swift 6.0+

## Build & Chạy ứng dụng

```bash
bash Scripts/build-app.sh
open build/NuoiEmCleaner.app
```

Chạy debug build nhanh:

```bash
bash Scripts/build-app.sh --debug
```

## Kiểm thử (Unit Tests)

```bash
swift test
```
