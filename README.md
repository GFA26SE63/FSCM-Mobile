# FSCM Mobile – Flutter (một app, theo vai trò)

App cho **Sales**, **Warehouse Keeper** và **Retailer** (FA26SE083 · GFA26SE63). Vai trò lấy theo tài khoản đăng nhập; mỗi vai trò có shell và thanh điều hướng riêng (nút Quét QR ở giữa, chuông thông báo góc phải).

## Kiểm kê kho

Thủ kho mở **Công việc kho** hoặc **Tài khoản → Kiểm kê & đối soát kho**. Màn hình dùng chung quyền `stocktakes` và các API capability với Portal; chỉ xem kho được phân công. Tạo phiếu, đếm số thùng/QR, lưu nháp và gửi duyệt; Admin xét duyệt trên Portal. Các thao tác cần có mạng, không chạy qua hàng đợi đồng bộ đơn hàng. Cài APK mới để có màn hình này; cập nhật Portal không tự cập nhật app.

Quy trình vận hành, bộ dữ liệu và 30 ca UAT: `FSCM-Backend/docs/testing/warehouse-stocktakes-uat.md` trong cùng workspace dự án.

## Chạy lần đầu

Nếu checkout không có thư mục nền tảng, sinh lại bằng Flutter; repo hiện tại đã có các thư mục này nên thông thường chỉ cần `flutter pub get`:

```bash
flutter create . --org vn.edu.fpt.fscm --platforms android,ios --project-name fscm_mobile
flutter pub get
flutter run --flavor staging --dart-define-from-file=env/appsettings.json
flutter test
```

Sau `flutter create`, thêm quyền camera cho `mobile_scanner`:
- Android `android/app/src/main/AndroidManifest.xml`: `<uses-permission android:name="android.permission.CAMERA" />`, và `minSdkVersion 21` trong `android/app/build.gradle`.
- iOS `ios/Runner/Info.plist`: `NSCameraUsageDescription` = "Quét mã QR tem hàng / nhận hàng".

Hướng dẫn build APK test/production và signing key: [Android APK delivery](docs/android-apk-delivery.md).

Ứng dụng luôn kết nối backend. Sao chép `env/development.example.json` thành
`env/appsettings.json`, điền URL và OAuth credentials, rồi dùng
`--dart-define-from-file=env/appsettings.json`. (`10.0.2.2` là máy host khi chạy Android emulator.)

Google sign-in trên Android/iOS cần Web/Server client ID; iOS cần client ID riêng:

```bash
flutter run --flavor staging --dart-define-from-file=env/appsettings.json
```

Windows dùng OAuth client riêng và callback loopback `http://localhost:8000`:

```bash
flutter run -d windows --dart-define-from-file=env/appsettings.json
```

## Chạy nhanh trên Windows

Trong PowerShell tại thư mục dự án:

```powershell
.\run_android.ps1
.\run_web.ps1
```

Android tự chọn nếu chỉ có một thiết bị đã cho phép USB debugging. Script dùng `adb` trong Android SDK, tự chuyển các cổng REST/GraphQL có địa chỉ loopback (`localhost`, `127.0.0.1`) qua USB; endpoint đã deploy không cần chuyển cổng. Không in nội dung cấu hình hoặc tự đổi địa chỉ BE.

Mặc định Android chạy debug với flavor `production` (package gốc); cấu hình kết nối vẫn lấy từ `env/appsettings.json`. Flavor `staging` là app TEST có package và dữ liệu riêng, không dùng chung bản nháp với app gốc. Script không gỡ app, xóa dữ liệu hoặc chạy `flutter clean`.

```powershell
.\run_android.ps1 -DeviceId <ID>
.\run_android.ps1 -Flavor staging
.\run_android.ps1 -NoReverse
.\run_web.ps1 -WebPort 5175
```

Cả hai script nhận `-ConfigFile <đường dẫn>` và chạy từ thư mục dự án dù được gọi từ thư mục khác. Web mặc định dùng Chrome tại `http://localhost:5174`; khi đổi cổng, cần cho phép đúng origin tương ứng ở CORS của BE. Nếu dùng CMD, gọi `powershell -File .\run_android.ps1` hoặc `powershell -File .\run_web.ps1`.

## Bản đồ khai báo điểm bán

VietMap cấp key theo nhóm dịch vụ, nên app dùng hai key riêng trong file cấu hình local
dùng với `--dart-define-from-file` (mẫu: `env/development.example.json`):

| Biến | Dùng cho |
|---|---|
| `VIETMAP_MAPS_API_KEY` | Tải bản đồ nền (raster tile) |
| `VIETMAP_SEARCH_API_KEY` | Autocomplete v4, Place v4, Reverse v4 |

Dùng nhầm key cho dịch vụ kia, VietMap trả HTTP 423. Hai key không vượt qua được giới hạn
quyền hay hạn mức của từng key. Không chép credential riêng của backend vào app và không
commit key thật (`env/appsettings.json` đã nằm trong `.gitignore`). Sau khi đổi key phải
dừng và chạy lại app. Chạy từ IDE thì cấu hình launch phải có
`"toolArgs": ["--dart-define-from-file=env/appsettings.json"]`. Thiếu Maps key thì không hiện
bản đồ; thiếu Search key thì không tìm/tự điền địa chỉ được nhưng vẫn chạm bản đồ đặt ghim
và nhập địa chỉ tay. Nếu tìm địa chỉ báo key chưa được cấp quyền (HTTP 423), bật
Autocomplete/Place/Reverse v4 cho Search key hoặc nạp thêm hạn mức trên VIETMAP Console.

Sales → Khai báo cửa hàng mới → **Chọn trên bản đồ**: gõ địa chỉ để xem gợi ý,
chọn kết quả hoặc chạm bản đồ để đặt ghim (địa chỉ tự điền theo ghim qua Reverse v4),
rồi bấm **Dùng vị trí này**. Nếu không tìm được địa chỉ tại ghim, hoặc địa chỉ đã sửa
tay, phải tích ô xác nhận địa chỉ khớp với ghim trước khi dùng vị trí.
Địa chỉ, `latitude`, `longitude`, `providerPlaceId` được gửi qua API khai báo
retailer hiện có. Chọn ghim thủ công không gán mã địa điểm giả. Mở sửa Draft/Rejected
giữ vị trí đã lưu; thoát màn chọn bản đồ không thay đổi form. Nếu đổi địa chỉ của
một vị trí đã chọn, xác nhận lại ghim trước khi lưu. Bản đồ cần mạng; nhập địa chỉ
không kèm tọa độ vẫn được giữ như luồng cũ vì BE cho phép. Không gọi API
`/map/geocode` của Admin để khai báo một retailer chưa tồn tại.

Tài liệu contract VietMap: [Autocomplete v4](https://maps.vietmap.vn/docs/map-api/autocomplete-version/autocomplete-v4/).

## Kiến trúc và cấu trúc thư mục

Ứng dụng dùng kiến trúc phân lớp hướng feature: `features` chỉ lo presentation theo vai trò, `data` sở hữu DTO/remote/local/repository, `core` cung cấp hạ tầng kỹ thuật, và `sync` điều phối offline queue. Riverpod là dependency injection + state management; UI không tự tạo API client/database.

```
lib/
├─ main.dart              bootstrap Flutter và SharedPreferences
├─ app/
│  ├─ app.dart            MaterialApp.router và app-level configuration
│  ├─ router.dart         go_router, auth redirect, route theo vai trò
│  ├─ theme.dart          Material theme
│  └─ shell/              navigation shell riêng cho Sales/WK/Retailer
├─ core/
│  ├─ auth/               session state và role
│  ├─ config/             env, timeout, device identity → OFF-{device}
│  ├─ network/            ApiTransport, Dio ApiClient, endpoint, ProblemDetails, connectivity
│  ├─ storage/            secure token persistence
│  └─ utils/              hàm thuần id/money/date/clock/status tone
├─ data/
│  ├─ models/             DTO/enum + JSON mapping, không gọi network/database
│  ├─ remote/             API adapter theo resource; chỉ request/response mapping
│  ├─ local/              AppDatabase, DAO, cache snapshot và offline queue
│  ├─ pricing/            tính giá tạm offline; server vẫn authoritative
│  └─ repositories/       facade nghiệp vụ kết hợp remote/local và expose providers
├─ sync/
│  ├─ sync_service.dart   lấy queue, gửi tuần tự, ghi kết quả server
│  └─ sync_queue_logic.dart hàm thuần cho ordering/retry, dễ unit test
├─ shared/
│  ├─ routes.dart         hằng số route duy nhất
│  ├─ theme/              token màu dùng chung
│  └─ widgets/            widget tái sử dụng, không phụ thuộc một feature cụ thể
└─ features/
   ├─ common/             màn dùng chung: splash, login, notification, profile
   ├─ sales/              presentation cho Sales, chia tiếp theo luồng nghiệp vụ
   ├─ warehouse/          presentation cho Warehouse Keeper
   └─ retailer/           presentation cho Retailer
```

Luồng phụ thuộc chuẩn:

```text
screen/widget → Riverpod repository/provider → remote API → ApiClient → ApiTransport
                                    ├──────→ local DAO → SQLite
                                    └──────→ pricing/offline logic
```

### Quy tắc khi implement thêm

- Screen chỉ render, giữ state giao diện ngắn hạn và gọi provider/repository. Không gọi Dio hay SQL trực tiếp từ `features`.
- `data/remote` không chứa state UI hoặc offline policy; repository là nơi quyết định đọc remote, fallback local, merge cache và invalidation.
- Model parse JSON ở `data/models`; tránh truyền `dynamic` qua repository boundary. Field/date/status phải giữ đúng contract backend.
- Mọi HTTP thật đi qua `ApiClient`/`ApiTransport` để Bearer token, ProblemDetails và `401` có một cách xử lý thống nhất.
- Command offline phải có UUID ổn định, thứ tự tạo, retry count và trạng thái rõ ràng. Retry cùng thao tác phải giữ cùng idempotency key; `409` cần tải lại version, không retry mù.
- Logic thuần (ordering, pricing tạm, formatter) tách khỏi widget để unit test. Kết quả pricing/allocation cuối cùng luôn lấy từ server sau sync.
- Route mới được khai báo ở `shared/routes.dart`, ghép vào đúng role branch trong `app/router.dart`; redirect theo role là UX guard, backend vẫn enforce quyền/scope.
- Widget chỉ đưa vào `shared/widgets` khi không mang ngữ nghĩa riêng của Sales/WK/Retailer; nếu có, đặt cạnh feature sử dụng.
- **Chi tiết mở bằng popup.** Màn có danh sách mà mỗi mục có thể xem chi tiết thì mỗi mục phải có nút/thao tác **"Chi tiết"**; bấm vào mở popup (`showDialog` hoặc `showModalBottomSheet`) hoặc màn chi tiết riêng qua route. **Không** mở rộng phần chi tiết ngay trong danh sách hay đẩy xuống cuối màn hình. Popup phải đóng được bằng nút "Đóng" và thao tác back của hệ điều hành.
- Khi thêm GraphQL, đặt client ở `core/network`, adapter ở `data/remote`, repository quyết định cache. GraphQL chỉ đọc; mọi create/update/scan/approve tiếp tục dùng REST theo backend hiện tại.

### Cách thêm một luồng mới

1. Tạo/cập nhật typed model và enum trong `data/models`.
2. Thêm remote adapter; nếu cần offline, thêm migration/DAO và quy tắc sync tương ứng.
3. Mở rộng repository/provider để che giấu nguồn dữ liệu khỏi UI.
4. Tạo screen/widget dưới đúng role/feature và đăng ký route.
5. Viết unit test cho logic thuần/repository quan trọng; chạy `dart format`, `flutter analyze`, `flutter test`.

Luồng offline của Sales: đơn lưu vào bảng `offline_order_queue` (clientRequestId UUID, payload, status, retryCount, error). Khi có mạng, `SyncService` gửi theo thứ tự tạo và lấy kết quả server làm cuối cùng. Backend hiện chưa có `POST /orders/sync`; trước khi release cần gửi từng queue item qua `POST /orders` với `clientOrderKey` ổn định, hoặc thống nhất bổ sung batch-sync endpoint.

## Lưu ý khi nối API thật

- Backend dùng `POST /api/v1/auth/login` với `email/password` và JWT refresh rotation; luồng số điện thoại cần một facade backend tương ứng hoặc phải đổi UI/model sang email.
- Đối chiếu model trong `data/models` với Swagger và sửa một phía cho thống nhất.
- Thời gian gửi lên server phải là ISO 8601 có `Z` hoặc offset (Npgsql từ chối DateTime không rõ múi giờ).
- Trước khi bàn giao thay đổi, chạy `dart format`, `flutter analyze` và `flutter test`.
