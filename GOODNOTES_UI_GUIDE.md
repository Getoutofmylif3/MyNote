# Hướng dẫn cho Antigravity: mặc giao diện GoodNotes lên mã nguồn Linwood Butterfly

Mục đích: biến giao diện của Linwood Butterfly (Flutter) thành giao diện theo bố cục GoodNotes hiện tại, chỉ dùng những tính năng đã có sẵn trong mã nguồn Butterfly. Không thêm tính năng mới, không đổi logic lõi, không đổi định dạng file.

> Cách dùng: đặt file này vào thư mục gốc dự án với tên `GOODNOTES_UI_GUIDE.md`. Tạo thêm `DESIGN.md`, `GEMINI.md` và thư mục `design-refs/` theo Mục 3, 8 và bộ prompt ở Mục 9. Chạy các lượt prompt theo đúng thứ tự, mỗi lượt xong phải dừng lại báo cáo và chờ duyệt mới làm lượt tiếp theo.

## 0. Thông tin mã nguồn đã rà soát (điểm tựa, không được đoán khác đi)
- Dự án: Linwood Butterfly, repo `github.com/LinwoodDev/Butterfly`, nhánh `develop`, phiên bản trong `app/pubspec.yaml`: `2.6.4-rc.1+209` (rà soát ngày 2026-11-26). Nếu bản của bạn khác phiên bản, Lượt 0 trong Mục 9 sẽ bắt Antigravity đối chiếu lại trước khi sửa bất cứ thứ gì.
- Cấu trúc monorepo: `app/` là ứng dụng Flutter (Dart, Flutter 3.50.1), `api/` là package `butterfly_api` chứa mô hình dữ liệu và định dạng file `.bfly`, `docs/` là tài liệu.
- Quản lý trạng thái: `flutter_bloc` + `replay_bloc` (`app/lib/bloc/document_bloc.dart`, các cubit trong `app/lib/cubits/`). Điều hướng: `go_router`. Icon: `phosphor_flutter`. Theme: `flex_color_scheme` + `dynamic_color`, Material 3. Vẽ mực: `perfect_freehand`. Nhận dạng cử chỉ/hình: `one_dollar_unistroke_recognizer`.
- Giấy phép: `app` AGPL-3.0, thư mục `api/` Apache-2.0. Nếu phát hành app đã sửa, phải giữ giấy phép và cung cấp mã nguồn theo AGPL-3.0.

### 0.1. Danh sách trắng tính năng — CHỈ được dùng những thứ này
- **25 công cụ** (khai báo tại `api/lib/src/models/tool.dart`, hành vi tại `app/lib/handlers/`):
  `select` (chọn/lasso), `hand` (di chuyển canvas), `import`, `undo`, `redo`, `label` (hộp chữ), `pen`, `eraser`, `collection`, `area`, `laser`, `shape`, `table`, `stamp`, `presentation`, `spacer`, `fullScreen`, `asset`, `export`, `texture`, `ruler`, `grid`, `eyeDropper`, `barcode`, `polygon`.
- **10 loại phần tử trên canvas** (`api/lib/src/models/element.dart`):
  `pen` (nét mực), `text`, `markdown`, `image`, `pdf`, `svg`, `shape`, `table`, `texture`, `polygon`.
- **Nền trang** (`api/lib/src/models/background.dart`, `texture.dart`): nền texture (mẫu kẻ ô/dòng/chấm do `SurfaceTexture.pattern` sinh), nền ảnh, nền SVG. Có hộp thoại nền tại `app/lib/dialogs/background/`.
- **Cấu trúc tài liệu**: nhiều trang (`page.dart`), thư mục trang, lớp/layer, vùng đặt tên (`area`), điểm mốc (`waypoint`), mẫu (`template .tbfly`), gói (`pack`: công cụ, thanh công cụ, bảng màu, font, texture, style chữ, stamp — `app/lib/dialogs/packs/`).
- **Màn hình sẵn có** (`app/lib/views/`): Home/start + recent (`home/`), Files dạng lưới/danh sách/thẻ (`files/`), màn hình soạn thảo `ProjectPage` (`main.dart`) gồm `PadAppBar` (`app_bar.dart`), `EditToolbar` (`toolbar/`), `NavigatorView` (`navigator/`: pages, areas, layers, waypoints, files), thanh thuộc tính (`property.dart`), zoom (`zoom.dart`), nút chỉ-bút (`pen_only_toggle.dart`), Cài đặt (`settings/`: general, personalization, behaviors, inputs, connections, data, experiments, logs).
- **Hộp thoại sẵn có** (`app/lib/dialogs/`): xuất file (PDF/SVG/ảnh/`.bfly`, xuất hàng loạt), nhập file (tài liệu/trang/camera), tạo tài liệu, tạo ghi chú nhanh, di chuyển/đổi tên file, đồng bộ, cộng tác (Swamp/WebSocket mã hoá đầu-cuối), trình chiếu (keyframe/transition), mật khẩu tài liệu, lớp, trang, hiệu chuẩn hiển thị.
- **Lưu trữ**: local-first, thư mục dữ liệu tuỳ chọn, đồng bộ WebDAV/Nextcloud qua `lw_file_system` (`app/lib/services/sync.dart`, `app/lib/api/file_system.dart`). Không tài khoản bắt buộc, không cloud độc quyền.

### 0.2. Danh sách đen — GoodNotes có nhưng Butterfly KHÔNG có, tuyệt đối không tự thêm
Antigravity bị cấm tạo mới các thứ sau, kể cả dạng nút bấm giả/placeholder:
- Nhận dạng chữ viết tay (OCR) và tìm kiếm trong chữ viết tay.
- Ghi âm đồng bộ với nét viết, thư viện ghi âm.
- Tính năng AI (tóm tắt, trợ lý, gợi ý).
- Marketplace/cửa hàng mẫu, tài khoản người dùng, đăng nhập, thuê bao.
- Băng dính (tape), ghi chú dính (sticky note) dạng widget riêng — Butterfly không có; muốn ghi chú thì dùng phần tử `text`/`markdown`/`stamp` sẵn có.
- Thanh tab mở nhiều tài liệu cùng lúc kiểu trình duyệt — Butterfly mở một tài liệu trong `ProjectPage`, chuyển tài liệu qua Home/Files. Không tự chế hệ thống tab đa tài liệu.
- Đồng bộ cloud độc quyền, chia sẻ link công khai, bình luận theo thời gian thực ngoài cơ chế cộng tác Swamp/WebSocket sẵn có.
- Chuyển chữ viết tay thành chữ in, kiểm tra chính tả chữ viết tay.
- Bất kỳ dependency mới nào trong `pubspec.yaml` ngoài danh sách đã có. Cần icon thì dùng `phosphor_flutter` sẵn có.

### 0.3. Ranh giới logic — nói rõ để Antigravity không hiểu lầm
Butterfly là canvas vô hạn có trang, vùng (`area`) và lớp (`layer`); GoodNotes là sổ trang cố định. Hướng dẫn này chỉ thay lớp trình bày và cách sắp xếp thao tác cho giống GoodNotes (thanh trên 2 hàng, menu phụ dạng viên thuốc, menu đối tượng nổi, thư viện lưới, panel trang). Không viết lại engine canvas thành mô hình trang cố định, không bỏ area/layer/waypoint, không đổi định dạng `.bfly`. Các tính năng riêng của Butterfly không có trong GoodNotes (`area`, `waypoint`, `layer`, `table`, `barcode`, `polygon`, `markdown`, `collection`) phải được giữ nguyên chức năng, chỉ được chuyển vào menu tràn "Công cụ khác" để thanh chính gọn như GoodNotes.

## 1. Bản đồ kiến trúc — Antigravity được sửa ở đâu, cấm sửa ở đâu

### 1.1. Được sửa (lớp trình bày)
| Khu vực | Đường dẫn | Việc được làm |
|---|---|---|
| Theme/màu/font | `app/lib/main.dart` (phần dựng ThemeData), `app/lib/cubits/settings.dart` (chỉ thêm giá trị mặc định hiển thị nếu cần) | Đặt seed màu, bo góc, mật độ theo DESIGN.md |
| Thanh trên soạn thảo | `app/lib/views/app_bar.dart` | Sắp xếp lại thành Hàng 1 kiểu GoodNotes |
| Thanh công cụ | `app/lib/views/toolbar/view.dart`, `components.dart`, `color.dart`, `label.dart`, `polygon.dart` | Sắp xếp thứ tự, trạng thái chọn, menu tràn |
| Thanh thuộc tính | `app/lib/views/property.dart`, `app/lib/selections/` (chỉ phần widget hiển thị) | Biến thành viên thuốc nổi kiểu Active Tool Menu / Object Menu |
| Panel điều hướng | `app/lib/views/navigator/*.dart` | Restyle thành panel Trang kiểu GoodNotes |
| Thư viện/Home | `app/lib/views/home/*.dart`, `app/lib/views/files/*.dart` | Restyle thành Library lưới |
| Zoom, chỉ-bút | `app/lib/views/zoom.dart`, `pen_only_toggle.dart` | Đặt lại vị trí/kiểu dáng |
| Hộp thoại | `app/lib/dialogs/**/*.dart` | Chỉ đổi kiểu dáng (bo góc, khoảng cách, nút), giữ nguyên logic |
| Cài đặt | `app/lib/settings/**/*.dart` | Chỉ đổi kiểu dáng, giữ nguyên mục cài đặt |
| Icon hiển thị | `app/lib/visualizer/tool.dart` | Ánh xạ công cụ → icon Phosphor gần nhất |

### 1.2. Cấm sửa (logic lõi)
- Toàn bộ `api/` (mô hình, định dạng file, converter, protocol). Không thêm/xoá/đổi trường dữ liệu.
- `app/lib/handlers/*.dart` — hành vi từng công cụ. Không đổi cách vẽ, xoá, chọn, nhận dạng hình.
- `app/lib/bloc/document_bloc.dart`, `app/lib/cubits/editor_*.dart`, `app/lib/renderers/**` — trạng thái tài liệu và render canvas. Không đổi sự kiện (event) hay thứ tự vẽ.
- `app/lib/services/**`, `app/lib/repositories/**`, `app/lib/api/**` — lưu file, đồng bộ, xuất/nhập. Không đổi đường dẫn, định dạng xuất, cơ chế sync.
- `app/pubspec.yaml` — không thêm dependency. Chỉ được sửa nếu Lượt 0 chứng minh thiếu asset khai báo, và phải báo cáo trước.

Nguyên tắc: nếu một thay đổi giao diện đòi hỏi sửa file ở Mục 1.2 thì dừng lại, báo cáo, không tự làm.

## 2. Bảng đối chiếu tính năng Butterfly → bố cục GoodNotes

### 2.1. Công cụ: vị trí trên thanh chính và menu tràn
| Thứ tự | Công cụ Butterfly | Vai trò kiểu GoodNotes | Ghi chú |
|---|---|---|---|
| 1 | `select` | Lasso Selection | Luôn đứng đầu cụm công cụ |
| 2 | `pen` | Pen (công cụ mặc định khi mở tài liệu) | Trạng thái chọn: ô trắng bo góc 12dp |
| 3 | `eraser` | Eraser | Giữ trên thanh chính vì Butterfly tách riêng — xem 4.3 |
| 4 | `label` | Text Box | Tạo phần tử text |
| 5 | `shape` | Shapes | Tạo phần tử shape |
| 6 | `import` (ảnh/PDF/SVG) | Insert Image/Document | Mở hộp thoại nhập sẵn có |
| 7 | `laser` | Laser Pointer | |
| 8 | `ruler` | Ruler (phụ kiện) | Đặt ở cụm phải, trước menu tràn |
| 9 | `hand` | Di chuyển canvas | Giữ ở cụm phải |
| 10 | Menu tràn "Công cụ khác" | Tools overflow (mũi tên xuống) | Chứa toàn bộ công cụ còn lại |

- Menu tràn "Công cụ khác": `collection`, `area`, `table`, `stamp`, `asset`, `texture`, `grid`, `polygon`, `barcode`, `eyeDropper`, `presentation`, `fullScreen`, `export`, `spacer`. Không công cụ nào bị ẩn mất.
- Cụm trái Hàng 2: nút mở/đóng Navigator, tìm kiếm trong tài liệu nếu bản hiện tại đã có ở `app_bar.dart` (không tự thêm tìm kiếm mới), nút cộng tác.
- Cụm phải Hàng 2: undo/redo (chỉ một nơi duy nhất — chọn viên thuốc nổi theo 4.3), thêm trang, xuất/chia sẻ, menu "..." của tài liệu.

### 2.2. Phần tử và menu đối tượng (Object Menu)
- `pen` (nét mực): màu, độ dày, độ mờ (nếu property hiện tại có), nhân bản, xoá, đưa lên/xuống lớp.
- `text`/`markdown`: cỡ chữ, đậm/nghiêng (theo style sẵn có trong `packs/styles`), màu, căn lề nếu có, nhân bản, xoá.
- `shape`/`polygon`/`table`: màu nét, màu nền, độ dày, nhân bản, xoá.
- `image`/`pdf`/`svg`: nhân bản, xoá, thứ tự lớp, khoá nếu property hiện tại có.
- Tay nắm chọn: khung viền xanh dương 2dp + tay nắm tròn xanh ở giữa 4 cạnh.
- Cấm thêm thuộc tính mới vào menu này.

### 2.3. Giấy/nền → mẫu giấy kiểu GoodNotes
- Hộp thoại nền sẵn có (`dialogs/background/`) giữ nguyên logic, trình bày thành lưới mẫu giấy có tên dễ hiểu theo các mẫu `SurfaceTexture.pattern` thật mà Lượt 0 liệt kê.
- Nền ảnh/SVG → mục "Giấy tuỳ chỉnh" trong cùng hộp thoại.
- Màu giấy mặc định: trắng ngà `#FDFCF7`; nền ngoài trang: trắng `#FFFFFF` (sáng) / xám đậm theo theme tối.

### 2.4. Trang, vùng, lớp → panel điều hướng
- `NavigatorView` giữ đủ 5 tab hiện tại (`pages`, `areas`, `layers`, `waypoints`, `files`).
- Tab `Pages` là tab mặc định, lưới 2 cột hình thu nhỏ, số trang dưới mỗi ô, trang đang chọn viền xanh 2dp, ô nét đứt "+" thêm trang ở cuối, nút menu nhỏ trên từng trang.
- Các tab `Areas`/`Layers`/`Waypoints`/`Files` giữ nguyên chức năng, hàng cao 48dp, icon Phosphor, vạch chia mảnh.

### 2.5. Thư viện (Home + Files) → Library kiểu GoodNotes
- Thanh bên trái (chỉ hiện khi chiều rộng ≥ 840dp): logo/tên app `MyNote` ở trên, các mục điều hướng lấy từ Home hiện tại, mục đang chọn nền `#DCE9F7`, chữ đậm.
- Vùng chính: tiêu đề lớn, cụm sắp xếp, nút đổi lưới/danh sách. Lưới không viền thẻ: bìa/thumbnail nổi trên nền trắng, tên tài liệu màu xanh dương 14sp có mũi tên menu, ngày sửa xám 12sp ở dưới. Ô đầu tiên là ô nét đứt "Mới..." + dấu `+`.

### 2.6. Những thứ giữ nguyên 100%, không "GoodNotes hoá"
Logic vẽ mực và làm mịn nét, nhận dạng hình, cử chỉ chạm/bút, zoom/pan canvas, lưu tự động, đồng bộ WebDAV, cộng tác, trình chiếu, xuất PDF/SVG/ảnh, nhập OneNote/Xournal++, phím tắt (`keybinder`).

## 4. Đặc tả từng màn hình
- **4.1. Màn hình soạn thảo**: Hàng 1 cao 48dp (`#24497F`), Hàng 2 cao 56dp (`#2E5A9E`). Tôn trọng `ToolbarPosition` sẵn có. Nút chỉ-bút góc dưới trái 48dp nền trắng bóng nhẹ.
- **4.2. Menu phụ theo công cụ (Active Tool Menu)**: viên thuốc nổi cao 52dp, cách Hàng 2 8dp.
- **4.3. Hoàn tác/Làm lại**: viên thuốc riêng 52dp góc trái canvas (một nơi duy nhất), mờ 40% khi rỗng.
- **4.4. Thư viện (Home/Files)**: thanh tìm kiếm bo tròn 999dp nền `surfaceVariant`.
- **4.5. Hộp thoại và Cài đặt**: bo góc 16dp, hàng cài đặt tối thiểu 56dp, nút chính viên thuốc `primaryBlue`.
- **4.6. Responsive tablet**: `≥1200dp` đủ 1 hàng + panel 300dp cạnh canvas; `840–1199dp` rút gọn icon phụ vào menu tràn + panel overlay; `<840dp` cuộn ngang + ẩn thanh bên thư viện.

## 5. Ánh xạ icon (Phosphor, bắt buộc)
`select`→`selection`, `hand`→`hand`, `pen`→`pencilSimple`/`penNib`, `eraser`→`eraser`, `label`→`textT`, `shape`→`shapes`, `import`→`imageSquare`/`filePlus`, `laser`→`cursorClick`/`crosshair`, `ruler`→`ruler`, `grid`→`gridFour`, `texture`→`squaresFour`, `area`→`frameCorners`, `collection`→`stack`, `stamp`→`stamp`, `asset`→`package`, `table`→`table`, `polygon`→`polygon`, `barcode`→`barcode`, `eyeDropper`→`eyedropper`, `presentation`→`presentationChart`, `fullScreen`→`arrowsOut`, `export`→`export`/`shareNetwork`, `undo`→`arrowUUpLeft`, `redo`→`arrowUUpRight`, `navigator`→`sidebarSimple`, cộng tác→`users`, thêm trang→`filePlus`, menu tràn→`caretDown`, menu tài liệu→`dotsThreeCircle`, đóng→`x`, home→`house`.

## 9. Prompt theo lượt
- **Lượt 0**: Kiểm kê mã nguồn thật (không sửa code)
- **Lượt 1**: Theme và token
- **Lượt 2**: Thư viện (Home + Files)
- **Lượt 3**: Khung soạn thảo 2 hàng
- **Lượt 4**: Viên thuốc menu phụ + hoàn tác/làm lại
- **Lượt 5**: Menu đối tượng khi chọn phần tử
- **Lượt 6**: Panel trang và điều hướng
- **Lượt 7**: Hộp thoại, nền giấy, Cài đặt (chỉ kiểu dáng)
- **Lượt 8**: Rà soát cuối và chống tính năng lạ

## 11. Giấy phép và thương hiệu
- Butterfly là AGPL-3.0 (`app/`) và Apache-2.0 (`api/`): giữ nguyên file `LICENSE` và ghi công Linwood Development.
- Cấm dùng tên, logo, icon gốc, bìa mẫu, ảnh chụp của GoodNotes trong app phát hành. Tên hiển thị của app là `MyNote`.
