# DESIGN.md — Hệ thống thiết kế giao diện MyNote (phong cách GoodNotes, tài sản gốc)

## Nguyên tắc
- Bố cục học theo GoodNotes hiện tại; mọi icon dùng Phosphor (phosphor_flutter), không dùng icon/logo/tên GoodNotes.
- Chỉ dùng tính năng có trong mã nguồn Butterfly (xem GOODNOTES_UI_GUIDE.md Mục 0.1). Không placeholder tính năng chưa có.
- Tên ứng dụng hiển thị: **MyNote**.

## Màu sắc
- primaryBlue (thanh trên): #2E5A9E; primaryBlueDark (tab đang mở): #24497F; onBlue: #FFFFFF
- selectionBlue (khung chọn, viền trang đang chọn): #1E7FE0
- selectedChipBg (chip công cụ đang chọn trong viên thuốc): #D6EBFA
- paperBg: #FDFCF7; canvasOutsideLight: #FFFFFF; surface: #FFFFFF; surfaceVariant: #F2F4F7
- ink: #1A1A1A; textPrimary: #1A1A1A; textSecondary: #6B7280; divider: #E5E7EB
- danger: #D64545 (chỉ dùng cho xoá)
- Theme tối: thanh trên #1F3A63, surface #1E1E1E, paperBg giữ nguyên (giấy không đổi màu theo theme).
- Dựng ColorScheme bằng flex_color_scheme với seed #2E5A9E; dynamic_color chỉ áp dụng khi người dùng bật trong Cài đặt sẵn có, mặc định tắt để giao diện ổn định.

## Chữ
- Font hệ thống mặc định của Flutter; không thêm font mới.
- Tiêu đề màn hình 20sp w600; tiêu đề mục 16sp w600; nội dung 14sp; phụ 12sp màu textSecondary; tên tài liệu trong lưới 14sp w500 màu #2E5A9E.

## Khoảng cách và hình khối
- Lưới 4dp; padding màn hình 16dp; khoảng cách giữa icon trên thanh 4dp.
- Bo góc: viên thuốc nổi 999dp; thẻ/popover 16dp; ô công cụ đang chọn 12dp; nút 12dp; thumbnail trang 8dp.
- Vùng chạm tối thiểu 48×48dp cho mọi nút trên thanh công cụ và menu.
- Bóng viên thuốc nổi: blur 12dp, offset (0,4), đen 12%.

## Thanh trên soạn thảo (2 hàng)
- Hàng 1 (tab tài liệu): cao 48dp, nền primaryBlueDark; trái: nút Home/về thư viện; giữa-trái: tên tài liệu chữ trắng 16sp + mũi tên xuống; phải: nút đóng tài liệu.
- Hàng 2 (công cụ): cao 56dp, nền primaryBlue; icon trắng 24dp; công cụ đang chọn: ô trắng bo 12dp chứa icon màu primaryBlue; vạch chia dọc trắng 24% giữa các cụm.
- Khi chiều rộng < 840dp: Hàng 2 được phép tràn ngang (cuộn ngang) hoặc rút gọn icon vào menu tràn; không được chồng chéo.

## Viên thuốc nổi (menu phụ / menu đối tượng)
- Nền trắng, cao 52dp, nổi cách Hàng 2 8dp, căn giữa vùng canvas (menu phụ) hoặc ngay trên vùng chọn (menu đối tượng).
- Chip đang chọn nền selectedChipBg bo 12dp; swatch màu mực hình tròn 28dp; swatch dạ quang/texture hình vuông bo 8dp 28dp; độ dày 3 mức dạng vạch ngang.
- Cụm Hoàn tác/Làm lại là viên thuốc riêng 52dp ở góc trái vùng canvas, mờ 40% khi không dùng được.

## Thư viện
- Nền trắng; thanh bên #F7F9FC rộng 260dp khi ≥840dp, ẩn khi hẹp hơn (thay bằng điều hướng dưới nếu bản hiện tại đã có, không tự thêm mới).
- Lưới: cột tự động theo chiều rộng, mỗi ô tối thiểu 150dp; bìa tỉ lệ 3:4; tên dưới bìa; ô "Mới..." nét đứt primaryBlue.

## Panel trang
- Rộng 300dp khi mở trên tablet ngang; lưới 2 cột; trang đang chọn viền selectionBlue 2dp; số trang 12sp dưới mỗi ô.

## Trạng thái
- Mọi nút phải có đủ: thường, đang chọn, vô hiệu (mờ 40%), nhấn (ripple Material).
- Không dùng màu đỏ ngoài hành động xoá. Không dùng gradient trên thanh công cụ.
