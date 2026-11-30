# Kiểm kê kho trên app

Ứng dụng Flutter bổ sung thao tác kiểm kê cho người dùng được cấp màn hình `stocktakes`, dùng chung API và quyền thao tác đã triển khai trên Portal. Thủ kho tạo phiếu trong kho được phân công, kiểm đếm theo lô bằng số thùng nguyên hoặc QR, lưu và gửi duyệt. Admin xét duyệt trên Portal; chỉ phê duyệt mới thay đổi tồn.

Chọn màn hình Flutter dùng API hiện có để tái sử dụng đăng nhập, camera và kiểm soát phiên bản. Không dùng WebView vì thao tác quét cần tích hợp camera và xử lý số đếm trên app. Không tạo thêm backend hoặc hệ quyền trùng lặp.

Điểm vào: Công việc kho và Tài khoản → Kiểm kê & đối soát kho; đường dẫn `/wk/stocktakes` và `/wk/stocktakes/:id`. Người chỉ được cấp kiểm kê có thể đăng nhập và vào thẳng danh sách này. Mọi nút thao tác kiểm tra API capability riêng, kể cả trường hợp chỉ có quyền gửi phiếu đã lưu.

Số đếm trống khác 0; QR tính theo nhãn được xác nhận, không tạo nhãn giả. Lưu phải gửi đầy đủ các dòng và phiên bản. Chênh lệch cần lý do trước gửi. Chốt lại tồn xóa tất cả kết quả nên cần xác nhận. Phiếu đã gửi hoặc hoàn tất chỉ đọc; phiếu bị từ chối cần chốt lại và đếm lại. Có cảnh báo khi rời kết quả chưa lưu.

Không đồng bộ ngầm/offline các điều chỉnh kho. Khi mất phản hồi tạo phiếu, thử lại cùng nội dung dùng cùng operationId. Xung đột phiên bản không tự ghi đè hoặc xóa kết quả. Giao diện phải xử lý tải lỗi, thử lại, danh sách rỗng, phân trang, nhiều kho, bàn phím và màn hình hẹp.

Kiểm chứng bằng unit/API/widget test và build Android. Hướng dẫn UAT nằm cùng tài liệu nghiệp vụ Backend, với bước thao tác, dữ liệu và kết quả mong đợi; kết quả thực thi do team ghi sau khi test.
