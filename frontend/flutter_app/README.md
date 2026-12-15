# RecallAI — Flutter frontend

Giao diện RecallAI chuyển từ [thiết kế Figma](https://www.figma.com/design/jtdPE6oTE3hNoAOn3FTbOS/Untitled?node-id=0-1) sang **Flutter / Dart**, có bố cục desktop và điện thoại, font Inter và tài nguyên Figma lưu cục bộ.

## Chạy dự án

Yêu cầu Flutter 3.38 trở lên / Dart 3.10 trở lên. Bản này được kiểm tra với Flutter 3.38.3 và Dart 3.10.1.

```powershell
cd frontend/flutter_app
flutter pub get
flutter run -d chrome
```

Chạy trên thiết bị Android đã cấu hình:

```powershell
flutter devices
flutter run -d <device-id>
```

Build web:

```powershell
flutter build web --release --no-web-resources-cdn
```

Bản web nằm trong `build/web`. Tùy chọn trên đóng gói tài nguyên renderer tại chỗ; giao diện không tải font Inter hay ảnh Figma từ URL tạm khi chạy.

## Phần giao diện đã chuyển

- Splash, giới thiệu, đăng nhập/đăng ký, chọn vai trò.
- Sinh viên: tổng quan, tài liệu, nhập PDF/văn bản mẫu, AI Learning Studio, PDF workspace, cấu hình/xem trước câu hỏi, làm quiz, kết quả/phân tích lỗi, flashcard, lịch ôn, thống kê, kế hoạch ôn thi, lớp học và bài giáo viên giao.
- Giáo viên: tổng quan, danh sách/chi tiết lớp, tạo câu hỏi, ngân hàng/biên tập câu hỏi, tạo/giao/quản lý bài kiểm tra, chấm điểm, thống kê và đề xuất ôn tập.
- Sidebar thu gọn trên desktop; drawer và thanh điều hướng trên điện thoại. Form nhập, bộ lọc, modal, trạng thái trống/lỗi/loading và điều hướng dùng widget Flutter.

[Đối chiếu 51 frame thiết kế với route Flutter](docs/FIGMA_SCREEN_MAP.md).

## Cấu trúc mã nguồn

```text
lib/
  main.dart                  # Khởi động, nạp manifest asset cục bộ
  recall_app.dart            # Theme, tiếng Việt, route
  design/recall_theme.dart   # Màu, chữ Inter và asset gốc Figma
  widgets/recall_widgets.dart# Button, card, bố cục, sidebar, biểu đồ
  models/demo_store.dart     # Dữ liệu và trạng thái giao diện mẫu
  screens/
    auth/                    # Login, register, onboarding, role selection
    student/                 # Documents, learning, flashcards, review, classes
    teacher/                 # Classes, questions, exams, grading, analytics
    settings/                # Account, preferences, navigation
assets/
  figma/                     # Ảnh/SVG gốc, không dùng screenshot cả màn hình
  fonts/                     # Inter và giấy phép OFL
  design_assets.json         # Asset theo frame Figma
```

## Phạm vi frontend

### Tài khoản và ngân hàng câu hỏi

Để dùng dữ liệu của tài khoản, chạy [backend RecallAI](../../backend/recallai/) đã cấu hình xác thực và có bảng ngân hàng câu hỏi (migration `0003_question_bank`). Truyền địa chỉ gốc của backend, không thêm `/api/v1`. Ví dụ khi chạy trên cùng máy:

```powershell
flutter run -d chrome --dart-define=RECALLAI_API_URL=http://localhost:8000
```

- Đăng nhập bằng tài khoản sinh viên hoặc giáo viên → **Tổng quan → Mở ngân hàng câu hỏi**. Giáo viên cũng có thể chọn **Ngân hàng câu hỏi** ở menu.
- **Thêm câu hỏi** để tự soạn 2–6 lựa chọn. Hoặc chọn **Nhập đề từ PDF / ảnh → Đọc đề bằng Datalab → Lưu vào ngân hàng**. Datalab cần được cấu hình trên backend. Chọn tối đa 200 câu mỗi lần và nhập chủ đề nếu muốn. Ứng dụng thông báo số câu đã lưu và số câu trùng.
- Tìm theo nội dung, chủ đề hoặc tên tệp. Bấm vào câu để xem chi tiết, mở menu bên cạnh để sửa hoặc xóa. Đánh dấu các câu rồi chọn **Luyện tập**. Câu chưa có đáp án không tính điểm.
- Chỉ câu hỏi bạn chọn lưu được giữ trong ngân hàng riêng của tài khoản. Lượt làm bài hiện tại không được lưu trên máy chủ.

### Flashcard cá nhân với AI

Đăng nhập tài khoản học sinh, vào **Flashcard cá nhân → Tạo thẻ với AI**. Chọn từ 1 đến 10 thẻ, nhập nội dung muốn ôn (tối đa 1.000 ký tự) hoặc chọn một tài liệu (tối đa 10 MB). Có thể kết hợp mô tả với tệp để chỉ định chủ đề trọng tâm. Hỗ trợ TXT UTF-8, PDF, JPG, PNG và WebP.

- Backend dùng Datalab để đọc ảnh/PDF (tối đa 6 trang đầu). Groq nhận mô tả và phần văn bản trích xuất giới hạn độ dài. Không tải lên dữ liệu cá nhân. Cấu hình khóa dịch vụ trên backend, **không** nhúng khóa vào Flutter.
- Xem trước, sửa nội dung hai mặt, đặt tên bộ thẻ rồi lưu cả bộ. Nếu cần thử lại thao tác lưu, giữ nguyên bản xem trước để tránh tạo trùng. Mở **Ôn bộ thẻ** và chạm thẻ để lật.
- Lưu và ôn thẻ dùng các bảng của migration `0004_classroom_learning`. Vẫn có thể tự soạn thẻ khi chưa cấu hình AI. Chế độ xem mẫu không gọi dịch vụ AI.

### Chế độ xem mẫu

`DemoStore` chỉ giữ trạng thái trong bộ nhớ để xem giao diện: chọn đáp án, kết quả, tạo thẻ, lịch mẫu, bài giao và biểu mẫu. Refresh hoặc chạy lại app sẽ trở về dữ liệu ban đầu. Một số biểu mẫu quản lý chỉ phục vụ trình diễn; backend sau này sẽ thay phần dữ liệu này.

Ngày/giờ trong lịch là dữ liệu minh họa 12/11/2026, không phải lịch nhắc chạy thật. Ví dụ ban đầu có 7/10 đúng, 3 câu SQL JOIN sai, đạt 70%. Tạo thẻ rồi chọn **Khó** sẽ hiển thị mốc ôn mẫu **12/11/2026 · 09:10**.

Không có thay đổi dữ liệu trong file Figma khi chạy frontend. Bản React/Vite cũ được giữ tại `../react_reference`.

## Kiểm tra

```powershell
flutter analyze
flutter test
flutter test test/question_bank_test.dart
flutter test test/flashcard_generation_test.dart
```

Các bài kiểm tra ngân hàng câu hỏi dùng HTTP và trình chọn tệp giả lập, không cần đăng nhập thật hoặc gửi tài liệu cho Datalab.

Các bài kiểm tra dựng màn hình ở 1440px và 390px, kiểm tra lỗi layout và dữ liệu mẫu của luồng quiz → flashcard → lịch ôn. Ảnh kiểm tra bản web có trong `validation/`.


Hướng dẫn tìm và sửa từng chức năng: [lib/screens/README.md](lib/screens/README.md).
