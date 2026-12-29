# Build app Hủ tiếu Q5 cho iOS (trên máy Mac)

App iOS chỉ build được trên máy Mac có Xcode (Apple không cho build iOS trên Windows).
Code Flutter dùng chung với Android, nên bản iOS có đủ màn hình như bản Android.

## 1. Cài công cụ (làm một lần)

1. Cài **Xcode** từ App Store, mở Xcode một lần để đồng ý điều khoản, rồi chạy trong Terminal:

   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -runFirstLaunch
   xcodebuild -downloadPlatform iOS
   ```

2. Cài **Homebrew** (nếu chưa có) theo hướng dẫn trên https://brew.sh, rồi cài Flutter và CocoaPods:

   ```bash
   brew install --cask flutter
   brew install cocoapods
   ```

3. Kiểm tra:

   ```bash
   flutter doctor
   ```

   Mục **Xcode** phải có dấu ✓. Mục Android Studio có thể bỏ qua.

## 2. Lấy code và cài thư viện

Giải nén `hutieu_mobile_mac.zip` (hoặc lấy thư mục `mobile` của dự án), rồi:

```bash
cd mobile
flutter pub get
```

Lần build iOS đầu tiên Flutter tự tạo `ios/Podfile` và tự chạy CocoaPods (mức iOS 14.0 đã đặt sẵn trong dự án),
không cần làm tay.

## 3. Chạy trên máy ảo iPhone (Simulator)

1. Mở Odoo trên Mac ở cổng 8069: bật port-forward lên cụm như mọi khi (hoặc chạy Odoo bằng Docker trên Mac).
2. Mở máy ảo và chạy app:

   ```bash
   open -a Simulator
   flutter run
   ```

3. Đăng nhập: **Máy chủ** `http://localhost:8069`, **Cơ sở dữ liệu** `hutieu`, tài khoản nhân viên (mật khẩu trong `.env`).

Build kiểm tra không cần chạy: `flutter build ios --simulator`.

## 4. Chạy trên iPhone thật

1. Mở `ios/Runner.xcworkspace` bằng Xcode → chọn **Runner** → tab **Signing & Capabilities**:
   - **Team**: chọn Apple ID của bạn (Xcode → Settings → Accounts để thêm). Apple ID miễn phí dùng được để thử, app chạy 7 ngày.
   - **Bundle Identifier**: nếu báo trùng, đổi thành tên riêng, ví dụ `vn.hutieu.hutieuMobile.tenban`.
2. Cắm iPhone vào Mac, bấm **Tin cậy** trên iPhone. Bật **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển**.
3. Odoo phải mở cho iPhone vào được qua mạng Wi-Fi của Mac:
   - Port-forward thêm `--address 0.0.0.0` để nghe trên mạng nội bộ (không chỉ localhost).
   - Lấy tên máy Mac: **Cài đặt hệ thống → Cài đặt chung → Chia sẻ → Tên máy chủ cục bộ** (dạng `ten-may.local`).
4. Chạy:

   ```bash
   flutter devices          # thấy tên iPhone
   flutter run -d <tên iPhone>
   ```

5. Đăng nhập với **Máy chủ** `http://ten-may.local:8069` (hoặc IP Wi-Fi của Mac, dạng `http://192.168.x.x:8069`).
   Bản chạy thử cho phép HTTP tới mạng nội bộ. Bản phát hành chỉ nhận địa chỉ **HTTPS**.
6. Lần đầu mở app trên iPhone nếu báo "Nhà phát triển không tin cậy": **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị** → tin cậy Apple ID của bạn.

## 5. Quyền iOS app sẽ hỏi

| Quyền | Khi nào | Khai báo trong `ios/Runner/Info.plist` |
|---|---|---|
| Camera | Quét mã vạch (kho, vé sự kiện), gọi video trong Thảo luận | `NSCameraUsageDescription` |
| Lưu ảnh | Lưu ảnh hóa đơn từ bảng Chia sẻ | `NSPhotoLibraryAddUsageDescription` |
| Micrô | Gọi thoại/video trong Thảo luận | `NSMicrophoneUsageDescription` |
| Face ID | Mở lại app khi đã bật Nhớ đăng nhập | `NSFaceIDUsageDescription` |
| Thông báo | Sau khi đăng nhập, nếu máy chủ đã có khóa thông báo (`docs/THONG-BAO-DAY.md`) | `ios/Runner/Runner.entitlements` (`aps-environment`) |
| Chạy nền (không hỏi) | Đổ chuông và giữ cuộc gọi khi khóa máy | `UIBackgroundModes`: `voip`, `audio` |
| Mạng nội bộ | Vào Odoo qua `localhost`/`.local` khi chạy thử | `NSAppTransportSecurity` → `NSAllowsLocalNetworking` |

Mọi quyền này cũng có trên Android (`AndroidManifest.xml`), hai bên luôn giữ đồng bộ.
Mức iOS tối thiểu: **14.0** (đủ cho mọi thư viện app dùng: quét mã, PDF, gọi WebRTC).

## 6. Lỗi thường gặp

| Lỗi | Cách xử lý |
|---|---|
| `CocoaPods not installed` | `brew install cocoapods`, rồi chạy lại `flutter run` |
| `No valid code signing certificates` | Làm bước 4.1 (chọn Team trong Xcode) |
| App báo "Không thể kết nối Odoo" | Kiểm tra port-forward đang chạy; iPhone thật phải dùng `ten-may.local`/IP Wi-Fi của Mac, không dùng `localhost` |
| CocoaPods báo phiên bản iOS thấp | Mở `ios/Podfile` (Flutter đã tạo), đặt `platform :ios, '14.0'`, chạy `cd ios && pod install && cd ..` |
| `Provisioning profile … doesn't include the aps-environment entitlement` | Tài khoản Apple miễn phí không ký được quyền thông báo. Dùng Team trả phí, vào **Signing & Capabilities** bấm **+ Capability → Push Notifications** |
| Đổi code xong muốn build sạch | `flutter clean && flutter pub get`, rồi `flutter run` |
