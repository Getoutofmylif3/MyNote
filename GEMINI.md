# GEMINI.md — Luật bắt buộc khi sửa giao diện Butterfly

1. Đọc GOODNOTES_UI_GUIDE.md và DESIGN.md trước mọi thay đổi. Xung đột thì GOODNOTES_UI_GUIDE.md thắng.
2. CHỈ dùng tính năng trong danh sách trắng (GOODNOTES_UI_GUIDE.md Mục 0.1). Danh sách đen (Mục 0.2) bị cấm tuyệt đối, kể cả nút giả/placeholder/TODO.
3. Không sửa: toàn bộ api/, app/lib/handlers/, app/lib/bloc/, app/lib/renderers/, app/lib/services/, app/lib/repositories/, app/lib/api/, và các cubit editor_* / transform. Cần sửa các file này thì DỪNG và báo cáo.
4. Không thêm dependency vào pubspec.yaml. Icon chỉ dùng phosphor_flutter. Font chỉ dùng mặc định.
5. Không đổi định dạng file .bfly, không đổi tên trường dữ liệu, không đổi đường dẫn lưu trữ.
6. Mọi màu/kích thước/bo góc lấy từ DESIGN.md. Không hard-code màu ngoài bảng token.
7. Mỗi lượt chỉ làm đúng phạm vi lượt đó (Mục 9). Xong lượt: chạy `flutter analyze`, liệt kê file đã sửa, dừng chờ duyệt. Không tự làm lượt tiếp theo.
8. Không xoá tính năng/công cụ/nút nào đang có. Thứ không vừa thanh chính thì đưa vào menu tràn "Công cụ khác".
9. Không dùng logo, tên, icon gốc của GoodNotes. Tên app hiển thị là tên của người dùng (MyNote).
10. Giữ nguyên mọi chuỗi dịch (l10n) hiện có; chuỗi mới (nếu bắt buộc) phải thêm vào file ARB gốc và ghi chú cần dịch.
