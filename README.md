# RecallAI

RecallAI là ứng dụng học tập đa nền tảng cho **giáo viên và học sinh**, chạy trên web và Android. Flutter gọi FastAPI; Supabase cung cấp xác thực và PostgreSQL; Datalab đọc đề, còn Groq hỗ trợ học và ôn tập.

## Tính năng demo

- **Giáo viên:** tạo lớp, mời học sinh vào lớp bằng Gmail trong ứng dụng, nhập đề từ PDF/ảnh, kiểm tra câu trích xuất và lưu vào ngân hàng. Chọn câu hỏi đã lưu để giao bài, xem điểm và công bố phản hồi.
- **Học sinh:** chấp nhận lời mời, làm và nộp bài, xem kết quả được công bố. Tạo flashcard thủ công hoặc dùng AI sinh **1–10 thẻ/lượt** từ mô tả hoặc tài liệu; xem trước, sửa rồi lưu vào bộ thẻ riêng.
- **Phân tích học tập:** xem tổng quan lớp và chủ đề cần ôn của từng học sinh từ bài đã chấm. Mở từng bài để xem câu sai. Báo cáo cơ bản không cần Groq; giáo viên chủ động chọn phân tích AI, và nếu AI không khả dụng, ứng dụng vẫn hiển thị gợi ý có sẵn.

## Chạy trên máy phát triển

Yêu cầu Python 3.11+, Flutter 3.38+ và một dự án Supabase để chạy luồng có đăng nhập. Chạy hai terminal từ thư mục repo. Các cổng dưới đây là **địa chỉ cục bộ**, không phải bản triển khai công khai.

**Terminal 1 — FastAPI (PowerShell)**

```powershell
cd backend/recallai
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -e ".[dev]"
if (!(Test-Path .env)) { Copy-Item .env.example .env }
```

Chỉ sao chép mẫu nếu chưa có `.env`. Điền cấu hình Supabase Auth/PostgreSQL và khóa Groq/Datalab trên backend, không đưa khóa vào Git hoặc Flutter. Đặt `RECALLAI_CORS_ORIGINS=["http://127.0.0.1:8336","http://localhost:8336"]`. Trên **dự án Supabase dành cho phát triển**, kiểm tra đúng đích trước khi áp dụng migration lớp học theo [hướng dẫn backend](backend/recallai/README.md).

```powershell
.\.venv\Scripts\python.exe -m app.database.check
.\.venv\Scripts\python.exe -m alembic upgrade head
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8335
```

Kiểm tra [Swagger](http://127.0.0.1:8335/docs) hoặc [health endpoint](http://127.0.0.1:8335/api/v1/health).

**Terminal 2 — Flutter Web**

```powershell
cd frontend/flutter_app
flutter pub get
flutter run -d chrome --web-port 8336 --dart-define=RECALLAI_API_URL=http://127.0.0.1:8335
```

Mở [web cục bộ](http://127.0.0.1:8336/). URL truyền cho Flutter không có hậu tố `/api/v1`. Khi chạy trên Android, thiết bị cần truy cập được API; xem [hướng dẫn Flutter](frontend/flutter_app/README.md) và [ghi chú nhập đề/Android](docs/EXAM_IMPORT.md).

## Mã nguồn chính

| Muốn xem | Mở tệp |
|---|---|
| Prompt và kiểm tra kết quả AI giáo viên | [groq_insights.py](backend/recallai/app/integrations/groq_insights.py) |
| Báo cáo từng học sinh, gợi ý không cần AI | [member_insights.py](backend/recallai/app/features/classrooms/member_insights.py), [individual.py](backend/recallai/app/features/learning_guidance/individual.py) |
| Tạo flashcard bằng Groq | [groq_flashcards.py](backend/recallai/app/integrations/groq_flashcards.py), [flashcard_generation.py](backend/recallai/app/features/classrooms/flashcard_generation.py) |
| Đọc đề Datalab, định dạng câu hỏi, lưu ngân hàng | [provider.py](backend/recallai/app/features/exam_import/provider.py), [parser.py](backend/recallai/app/features/exam_import/parser.py), [question_bank/router.py](backend/recallai/app/features/question_bank/router.py) |
| Giao bài, nộp bài và chấm điểm | [assignments.py](backend/recallai/app/features/classrooms/assignments.py) |
| Khởi tạo API, xác thực, schema | [main.py](backend/recallai/app/main.py), [accounts/router.py](backend/recallai/app/features/accounts/router.py), [migration 0004](backend/recallai/migrations/versions/0004_classroom_learning.py) |
| Giao diện báo cáo và flashcard | [learner_insights.dart](frontend/flutter_app/lib/features/classroom/learner_insights.dart), [flashcard_composer.dart](frontend/flutter_app/lib/features/classroom/flashcard_composer.dart) |

Chạy `python -m pytest` trong môi trường backend và `flutter test` trong thư mục Flutter. [Tài liệu chuyển giao Figma cũ](README-RecallAI.md) được giữ riêng để tham khảo.
