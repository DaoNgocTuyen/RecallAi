# Nhập đề từ PDF / ảnh

Route: `/exam-import`. Điểm vào trong **Luyện tập AI → Nhập đề từ PDF / ảnh**,
hoặc **Giáo viên → Tạo bài kiểm tra → Nhập đề từ PDF / ảnh**.

```text
exam_import_screen.dart          chọn tệp, gọi API, điều phối trạng thái
models/imported_exam.dart        JSON/schema câu hỏi và khối nội dung
services/exam_import_api.dart    multipart HTTP, timeout và thông báo lỗi
services/exam_geometry_pipeline.dart  dựng SVG tùy chọn, lỗi riêng từng hình
widgets/exam_content.dart        chữ, LaTeX, bảng, ảnh; dùng cho câu và lựa chọn
widgets/imported_question_preview.dart  nội dung câu và lựa chọn chỉ đọc
widgets/geometry_review.dart     so ảnh gốc và SVG, chọn hình dùng trong bài làm
screens/exam_review.dart         danh sách câu hỏi, bắt đầu làm bài, xem JSON
screens/imported_exam_attempt.dart  làm bài, nộp, kết quả; tách khỏi DemoStore
```

Backend: `backend/recallai/app/features/exam_import/`.
Hướng dẫn toàn luồng: `docs/EXAM_IMPORT.md` ở thư mục gốc repository.
