# Module nhập đề PDF / ảnh

Đây là luồng **số hóa đề đã có câu trắc nghiệm**, không sinh câu mới từ bài giảng.

PDF/ảnh → Datalab Convert → danh sách câu hỏi → làm bài → kết quả.

## Tìm module ở đâu

Frontend: `frontend/flutter_app/lib/features/exam_import/`.

Backend: `backend/recallai/app/features/exam_import/`:

| File | Trách nhiệm |
| --- | --- |
| `router.py` | Upload, giới hạn tệp, kiểm tra định dạng, status |
| `provider.py` | Datalab Convert bất đồng bộ, polling, timeout, xử lý lỗi |
| `parser.py` | Tách câu, lựa chọn A–F và đáp án in rõ ràng |
| `content.py` | Giữ thứ tự chữ/công thức/bảng/ảnh trong câu và từng lựa chọn |
| `schemas.py` | Schema JSON có version |
| `geometry/schemas.py` | Điểm, đoạn thẳng, ellipse, nhãn, quan hệ dựng hình |
| `geometry/service.py`, `prompt.py` | Vision → geometry JSON; tối đa một lượt sửa schema |
| `geometry/renderer.py` | Tính quan hệ hình học và xuất SVG từ các primitive cho phép |
| `geometry/router.py` | API dựng lại bằng AI và vẽ JSON đã sửa |

API: `GET /api/v1/exam-import/status`, `POST /api/v1/exam-import/extract`.
POST nhận multipart field `file` và trả một đề JSON. Cấu trúc cùng ví dụ nằm tại
`frontend/flutter_app/assets/exam_import/sample_exam.json`.

## Chạy trên máy này

Thư viện Python nằm trong `.venv` của backend trên ổ D, Pub cache nằm tại
`D:\DevCache\pub-cache`. Không cần database hoặc Supabase cho module này.

Terminal backend:

```powershell
cd "D:\Learn\Đa nền tảng\RecallAi\backend\recallai"
# Tạo .env theo .env.example, thêm RECALLAI_DATALAB_API_KEY.
# RECALLAI_CORS_ORIGINS=["http://localhost:3000","http://127.0.0.1:3000"]
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8010
```

Terminal frontend:

```powershell
cd "D:\Learn\Đa nền tảng\RecallAi\frontend\flutter_app"
$env:PUB_CACHE="D:\DevCache\pub-cache"
& "D:\DevTools\flutter_3.47.9\bin\flutter.bat" run -d chrome --web-port 3000 --dart-define=RECALLAI_API_URL=http://127.0.0.1:8010
```

Mở `http://localhost:3000/#/exam-import`.

Flutter 3.47.9 trên Windows có thể lỗi LSP với đường dẫn Unicode khi analyze.
Máy này có junction `D:\DevTools\RecallAiDemo` trỏ tới frontend thật trên ổ D;
có thể chạy `flutter analyze` hoặc `flutter test` từ đó.

## Chạy trên Android

Khởi động backend trên máy phát triển ở cổng 8010 như trên. Từ
`frontend/flutter_app`, chạy trên Android Emulator:

```powershell
flutter run -d <emulator-id> --dart-define=RECALLAI_API_URL=http://10.0.2.2:8010
flutter build apk --debug --dart-define=RECALLAI_API_URL=http://10.0.2.2:8010
```

APK debug nằm tại `build/app/outputs/flutter-apk/app-debug.apk`. Với điện thoại
kết nối USB, chạy `adb reverse tcp:8010 tcp:8010` rồi dùng
`RECALLAI_API_URL=http://127.0.0.1:8010`. Bản phát hành dùng URL HTTPS của backend.

Trong app, mở **Luyện tập AI → Nhập đề từ PDF / ảnh** hoặc
**Tạo đề → Nhập đề từ PDF / ảnh**. App dùng trình chọn tệp hệ thống Android.

## Cách thử

1. Để thử đề mẫu, chọn **Xem giao diện mẫu** rồi mở màn nhập đề, hoặc mở `/#/demo/exam-import` trên Web. Bấm **Thử đề mẫu có công thức, bảng và hình** để xem nội dung có sẵn.
2. Chọn PDF/PNG/JPG/WebP, bấm **Đọc đề bằng Datalab** để gọi dịch vụ thật.
3. Xem danh sách câu hỏi và lựa chọn ngay khi Datalab đọc xong đề.
4. Bấm **Bắt đầu làm** để làm toàn bộ đề.
5. Nộp để xem kết quả. Câu không có đáp án được ghi là chưa chấm, không tính sai.
6. **Xem JSON → Sao chép JSON** giúp kiểm tra/chuyển giao dữ liệu.

Ảnh đề minh họa để upload: `backend/recallai/tests/fixtures/exam_import_demo.png`.
Tái tạo fixture: `python backend/recallai/tests/make_exam_import_fixture.py`.

## Giới hạn bản thử nghiệm

- Tệp tối đa 25 MB; ảnh tối đa 20 triệu pixel; Datalab mặc định đọc 6 trang đầu.
- Chỉ tách câu có đánh số và ít nhất hai lựa chọn liên tiếp A, B, ... F. Nội dung
  không tách được được báo lại; phải đối chiếu số câu với nguồn. Chưa xử lý mọi
  kiểu bố cục, câu nhiều trang, lựa chọn hoàn toàn bằng hình hoặc bảng đáp án phức tạp.
- Bảng HTML có ô gộp được mở thành lưới với ô trống; chưa giữ hình thức ô gộp.
- Hình mặc định dùng ảnh gốc Datalab trích xuất. Có thể dựng lại hình học thành
  SVG theo luồng bên dưới. Không đảm bảo nhận diện chính xác mọi hình hoặc nhãn.
- Chỉ nhận đáp án từ dòng `Đáp án: B` hoặc khóa dạng `ĐÁP ÁN / 1-A 2-B`.
  Không lấy dấu tick, khoanh, chữ in đậm làm đáp án. Đáp án nhận diện được hiển thị ở kết quả.
- Đề/bài làm chỉ lưu trong bộ nhớ màn hình, không lưu database hoặc lịch sử.
- Endpoint dành cho demo local. Chưa có xác thực upload, quota theo người dùng,
  worker, lưu tệp lâu dài hoặc khôi phục job. Không public backend này trực tiếp.
- Mỗi tiến trình backend chỉ xử lý một yêu cầu Datalab cùng lúc; yêu cầu khác
  nhận lỗi bận. Timeout toàn lượt được cấu hình bằng `RECALLAI_DATALAB_TIMEOUT_SECONDS`.
- Nội dung đề gửi sang dịch vụ Datalab khi người dùng bấm đọc; key chỉ ở backend.

## Dựng lại hình học thành SVG

Ảnh hình → Groq Vision → geometry JSON có schema → backend dựng SVG → đối chiếu
ảnh gốc/SVG → xác nhận dùng SVG → làm bài. Datalab chỉ đảm nhiệm OCR/trích ảnh.
SVG được tạo từ điểm, đoạn thẳng, ellipse, nhãn; không nhúng lại ảnh vào SVG.

Thêm `RECALLAI_GEOMETRY_API_KEY` vào `.env` backend; model mặc định
`RECALLAI_GEOMETRY_MODEL=qwen/qwen3.8-27b`. Không cần cài thêm thư viện.
Khi bấm **Dựng lại hình bằng AI**, riêng hình và ngữ cảnh câu được gửi tới Groq.
Mỗi lượt có tối đa hai lần gọi nếu lần đầu trả JSON không hợp lệ; kết quả hợp lệ
được cache trong tiến trình một giờ, tối đa 16 hình.

- Danh sách câu hỏi hiển thị ảnh gốc ngay sau khi đọc đề. Khi bấm **Dựng SVG cho hình**,
  app gửi ảnh hình học và ngữ cảnh câu tới Vision. Nếu dựng thất bại, lỗi hiện cạnh
  ảnh gốc và có thể thử lại từng hình.
- Nút **Thử đề mẫu** mở đề có sẵn từ ứng dụng.
- **Đã đối chiếu · Dùng SVG trong bài làm** mới chọn bản vector cho bài làm/kết quả.
  Có thể quay về ảnh gốc.
- Ảnh nguồn, geometry JSON, SVG và trạng thái lựa chọn đều được giữ khi xuất JSON.
- Bản thử hỗ trợ sơ đồ hình học bằng đoạn thẳng/ellipse, kể cả hình chiếu nón.
  Chưa có cung tùy ý, ký hiệu góc, nét cong tổng quát hay công thức LaTeX trong nhãn.
  Model có thể đặt sai nhãn/kích thước hoặc bỏ nét: phải đối chiếu trước khi dùng.
  Hình không hỗ trợ hoặc lỗi dịch vụ giữ nguyên ảnh gốc và báo lỗi để thử lại.

API bổ sung:

- `POST /api/v1/exam-import/geometry/rebuild`: `{image: dataURI, context: text}`.
- `POST /api/v1/exam-import/geometry/render`: geometry spec; không cần key AI.
- Status trả thêm `geometry_configured`.

Giao diện ở `widgets/geometry_review.dart`; render đã chọn dùng chung qua
`widgets/exam_content.dart` trong màn duyệt, bài làm và kết quả.

## Kiểm tra

```powershell
# backend/recallai
.\.venv\Scripts\python.exe -m pytest
.\.venv\Scripts\python.exe -m ruff check app/features/exam_import tests/test_exam_import.py

# frontend/flutter_app
flutter analyze
flutter test test/exam_import_test.dart
flutter test test/exam_geometry_test.dart
flutter test test/exam_geometry_pipeline_test.dart
```

Kết quả xác minh ngày 11/12/2026:

- Backend: 34 test đạt, Ruff không báo lỗi trong phần module.
- Flutter: toàn bộ 124 test ở lượt kiểm tra tích hợp đạt; sau khi bổ sung kiểm tra
  sửa đáp án, 6 test riêng của module đạt. Analyzer không báo lỗi.
- Luồng SVG: 3 test Flutter bổ sung đạt, gồm 390/1440px, giữ ảnh nguồn,
  xác nhận SVG, xuất JSON và lỗi hình không hỗ trợ. Vision thật đã được thử
  với hình nón; có SVG thực nhưng vị trí một số nhãn vẫn cần chỉnh khi duyệt.
- Trình duyệt luồng hình: upload → dựng hình → chọn SVG → xác nhận câu → làm bài
  đạt ở 1440px và 390px, không có page error. Lượt trình duyệt replay kết quả
  Vision đã ghi từ lần gọi thật; API vẽ JSON được kiểm tra trên backend đang chạy.
- Bản tự động: test pipeline bổ sung đạt, gồm hình trong thân câu và lựa chọn,
  giữ nguồn và báo lỗi từng hình. Browser xác nhận dựng đúng một lần ngay sau OCR,
  không cần bấm dựng hình, ở cả hai kích thước. Analyzer không báo lỗi.
- Datalab thật: ảnh minh họa tách đủ 3 câu, trích hình tam giác, ghép đáp án A/B;
  câu không có đáp án vẫn để trống. Giữ cảnh báo với hình được ghép lại theo thứ tự đọc.
- Trình duyệt Edge: upload/xem lại và render chữ, toán, bảng, ảnh ở 1440px/390px
  không có page error. Kiểm tra upload trên trình duyệt replay phản hồi Datalab
  đã ghi từ lượt gọi thật, không gọi OCR tính phí lại cho từng kích thước.
- Ảnh kiểm tra và `browser-results.json`: `.impeccable/review/`.
