# Backend RecallAI

Backend Python dùng FastAPI, tổ chức theo tính năng trong một ứng dụng. Hiện có server, tài liệu OpenAPI và endpoint kiểm tra tiến trình. Supabase PostgreSQL là cơ sở dữ liệu chính. Xác thực bằng email dùng Supabase Auth. Các màn hình học tập vẫn dùng dữ liệu mẫu.

## Cấu trúc

```text
backend/recallai/
├── .env.example
├── .gitignore
├── pyproject.toml
├── alembic.ini
├── migrations/             # Lịch sử thay đổi schema PostgreSQL
├── tests/                  # Kiểm thử hợp đồng HTTP
└── app/
    ├── main.py              # Tạo và cấu hình ứng dụng FastAPI
    ├── api/v1/
    │   ├── router.py        # Gom router dưới /api/v1
    │   └── health.py        # Kiểm tra server đang phản hồi
    ├── core/config.py       # Biến môi trường RECALLAI_*
    ├── database/            # Engine PostgreSQL, session và kiểm tra kết nối
    ├── integrations/        # Client Gemini và dịch vụ lưu tệp
    └── features/
        ├── accounts/        # Tài khoản và xác thực
        ├── documents/       # Tệp và tham chiếu trang hoặc mục
        ├── quizzes/         # Sinh câu hỏi, bài làm và chấm điểm
        ├── reviews/         # Flashcard và lịch ôn
        └── classrooms/      # Lớp học và bài giáo viên giao
```

## Các lớp trong từng tính năng

Cấu trúc dự kiến của module `documents` khi triển khai luồng tải và đọc tài liệu.

```text
app/features/documents/
├── __init__.py
├── router.py       # Endpoint tải lên, xem trạng thái và đọc tài liệu
├── schemas.py      # Dữ liệu yêu cầu và phản hồi của API
├── service.py      # Kiểm tra tệp, điều phối trích xuất và lưu kết quả
├── repository.py   # Truy vấn và lưu tài liệu cùng các đoạn trích
└── models.py       # Mô hình ORM khi tích hợp PostgreSQL
```

- **Router** nhận yêu cầu HTTP, lấy dependency qua FastAPI và gọi service. `app/api/v1/router.py` đăng ký router của từng tính năng.
- **Service** điều phối nghiệp vụ và quyết định khi nào một thao tác cần được lưu trong cùng giao dịch. Service nhận repository qua dependency để có thể kiểm thử với dữ liệu giả.
- **Repository** đọc và ghi dữ liệu. Cấu hình kết nối và session dùng chung nằm trong `app/database/`. Trong một thao tác có nhiều lần ghi, các repository dùng chung session để có thể commit hoặc rollback cùng nhau.
- **Integrations** chứa adapter gọi Gemini hoặc lưu tệp. Ví dụ, service của `quizzes` gọi adapter Gemini để sinh câu hỏi, rồi dùng repository của `quizzes` để lưu kết quả.

Các thư mục tính năng hiện là chỗ đặt mã. Thêm các file theo cây trên cùng lúc với nghiệp vụ tương ứng. Health endpoint chỉ trả trạng thái tiến trình, nên nằm trực tiếp trong `api/v1/`.

## Thiết lập trên Windows

Chạy các lệnh từ thư mục gốc của repo với Python 3.11 trở lên.

```powershell
cd backend/recallai
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -e ".[dev]"
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload
```

Mở [Swagger UI](http://127.0.0.1:8000/docs) hoặc kiểm tra [health endpoint](http://127.0.0.1:8000/api/v1/health), kết quả là `{"status":"ok"}`. Endpoint này kiểm tra tiến trình API.

Nếu Flutter Web cần gọi API, sao chép `.env.example` thành `.env` và cấu hình origin của frontend, ví dụ `RECALLAI_CORS_ORIGINS=["http://localhost:3000"]`. Mặc định danh sách origin rỗng. Giữ khóa dịch vụ trong biến môi trường backend.

## Tạo flashcard bằng Groq

- Giữ khóa ở backend. Đặt `RECALLAI_GROQ_API_KEY` trong `.env` nếu muốn dùng khóa riêng. Nếu chưa đặt, backend dùng khóa Groq của `RECALLAI_GEOMETRY_API_KEY` khi khóa đó có tiền tố `gsk_`. Không gửi khóa qua Flutter. Dùng `RECALLAI_DATALAB_API_KEY` cho PDF và ảnh; TXT hoặc mô tả riêng không cần Datalab.
- Học sinh đã xác nhận email gửi `POST /api/v1/me/flashcard-decks/generate` với Bearer token và `multipart/form-data`: `count` từ 1 đến 10, kèm `description` (tối đa 1.000 ký tự), `file` hoặc cả hai. Một tệp tối đa 10 MiB: TXT UTF-8, PDF, JPG/JPEG, PNG hoặc WebP. Datalab đọc tối đa 6 trang đầu, có thể ít hơn nếu cấu hình thấp hơn. Không dùng tài liệu cá nhân hay tài liệu chưa được phép gửi cho bên xử lý.
- Mỗi lượt hợp lệ gọi [Groq](https://console.groq.com/docs/structured-outputs) một lần với `openai/gpt-oss-20b`, mô tả và trích đoạn văn bản, không gửi tên tệp hay thông tin tài khoản. Ứng dụng giới hạn 10 thẻ mỗi lần; [hạn mức Groq](https://console.groq.com/docs/rate-limits) còn tùy tài khoản. Giới hạn đồng thời trên mỗi tiến trình: 2 lượt, tối đa 1 lượt/học sinh. Khi gặp HTTP 429, chờ trước khi thử lại; không tự động gọi lại.
- Phản hồi `{cards:[{front,back}],source_truncated:bool}` là bản xem trước, chưa ghi vào cơ sở dữ liệu. Với tài liệu dài, backend tìm các đoạn liên quan trong tối đa 100.000 ký tự đầu. `source_truncated` báo khi chỉ dùng trích đoạn hoặc có thể đã chạm ngưỡng trang. Hãy kiểm tra nội dung trước khi lưu.
- Lưu bộ thẻ riêng tư bằng `POST /api/v1/me/flashcard-decks` với `{name,cards,client_request_id}` (1–10 thẻ và UUID). Các thẻ được lưu trong một giao dịch. Gửi lại cùng UUID và nội dung nếu bị mất kết nối để tránh lưu trùng. Trả 201 khi tạo, 200 khi đã có bộ y hệt, 409 khi UUID trùng nhưng nội dung khác. Vẫn hỗ trợ tạo bộ trống thủ công bằng `{name}`. Bảng lưu thẻ thuộc migration `0004_classroom_learning`; luồng AI không cần migration mới.

## Gợi ý ôn tập theo từng học sinh

`GET /api/v1/classrooms/{classroom_id}/dashboard` chỉ dành cho giáo viên sở hữu lớp. Điểm trung bình lớp là trung bình cộng điểm phần trăm của tất cả bài đã chấm của thành viên đang học, mỗi bài có trọng số như nhau. Giữ nguyên điểm 0 thật; nếu chưa có bài đã chấm thì điểm là null. Bài nháp và bài chưa nộp không góp vào mẫu số. Bảng lớp xếp tối đa năm chủ đề theo số học sinh có câu sai, sau đó theo tổng số lỗi; từng học sinh có tối đa ba chủ đề. Không gọi AI khi tải bảng.

- Chỉ giáo viên sở hữu lớp xem được báo cáo của thành viên đang tham gia. `GET /api/v1/classrooms/{classroom_id}/members/{student_id}/learning-insights` dùng kết quả đã chấm trong lớp này, không gọi Groq. Số câu bỏ trống hiển thị riêng, không dùng để suy luận lỗi. Bảng nhận xét tổng quan không hiện chi tiết câu hỏi hay đáp án. Danh sách lịch sử chứa từng lượt đã chấm (mới nhất trước), thời điểm nộp, điểm phần trăm và số câu đúng/sai/bỏ trống. Khi giáo viên chọn một bài, ứng dụng mới tải câu hỏi và đáp án từ bản đề đã giao qua `GET /api/v1/assignments/{assignment_id}/submissions/{attempt_id}`.
- `POST /api/v1/classrooms/{classroom_id}/members/{student_id}/learning-insights` với `{"use_ai":true}` sau khi giáo viên xác nhận mới gọi Groq. Một lượt dùng tối đa sáu ví dụ (mỗi mục một câu), bao gồm trích đoạn câu hỏi và hai phương án liên quan. Không chuyển hồ sơ, tên lớp, tên bài, ảnh, nhận xét hoặc mã học sinh. Vẫn cần kiểm tra tài liệu không có thông tin riêng trước khi gửi.
- AI chỉ được chọn cụm kiến thức có trong dữ liệu và một cách ôn tập. Không kết luận năng lực từ một lần sai. Nếu không có câu sai, không yêu cầu AI phân tích. Nếu thiếu khóa, hết hạn mức hoặc AI trả dữ liệu không hợp lệ, báo cáo vẫn dùng gợi ý tại chỗ. Báo cáo không sửa điểm hay tự gửi phản hồi cho học sinh.

## Kết nối Supabase PostgreSQL

1. Trong dashboard Supabase, chọn **Connect → Session pooler** và sao chép URL PostgreSQL. Dùng Session pooler cổng `5432` khi máy chạy FastAPI kết nối qua IPv4. Nếu môi trường hỗ trợ IPv6, có thể chọn **Direct connection**. [Hướng dẫn kết nối Supabase](https://supabase.com/docs/guides/database/connecting-to-postgres)
2. Tạo `.env` từ `.env.example` nếu chưa có, rồi đặt `RECALLAI_DATABASE_URL` bằng URL đã sao chép. Thay phần mật khẩu bằng mật khẩu database đã URL-encode, ví dụ `@` thành `%40`. Giữ URL trong môi trường backend.
3. Chạy lệnh kiểm tra từ `backend/recallai/` sau khi cài phụ thuộc. Lệnh chỉ thực hiện `SELECT 1`.

```powershell
.\.venv\Scripts\python.exe -m app.database.check
```

Backend dùng SQLAlchemy và Psycopg 3. Kết nối mặc định dùng `sslmode=require`. Có thể dùng `sslmode=verify-full` cùng `sslrootcert` để xác minh chứng chỉ và hostname. [Cấu hình TLS của Supabase](https://supabase.com/docs/guides/platform/ssl-enforcement)

Các endpoint dùng dữ liệu có thể lấy một session theo request qua `Annotated[Session, Depends(get_db_session)]`. Với session đồng bộ, dùng endpoint `def` cho các thao tác truy vấn. Service chịu trách nhiệm commit cho thao tác ghi. Khi chưa có URL, API vẫn chạy và endpoint health vẫn kiểm tra tiến trình.

## Bảng người dùng và migration

Flutter đăng ký bằng họ tên, email và mật khẩu, sau đó cho chọn giao diện sinh viên hoặc giáo viên. Bảng `recallai.users` lưu họ tên và lựa chọn giao diện. ID hồ sơ tham chiếu `auth.users.id`, nơi Supabase Auth quản lý thông tin đăng nhập. `preferred_workspace` phục vụ điều hướng. Quyền quản lý lớp hoặc giao bài sẽ được kiểm tra ở backend theo quyền của từng lớp. [Quản lý dữ liệu người dùng trong Supabase](https://supabase.com/docs/guides/auth/managing-user-data)

Chạy migration từ `backend/recallai/` với `RECALLAI_DATABASE_URL` trỏ tới database cần cập nhật. Tài khoản chạy migration cần quyền tạo schema và tham chiếu bảng Auth.

```powershell
.\.venv\Scripts\python.exe -m alembic upgrade head
.\.venv\Scripts\python.exe -m alembic current
```

Backend tạo hồ sơ khi đăng nhập lần đầu hoặc khi đăng ký nếu Supabase cấp phiên. Người dùng chọn vai trò một lần sau khi đăng nhập. Backend ghi thời điểm lựa chọn vào `workspace_selected_at` và trả vai trò đã lưu ở các lần đăng nhập sau. Hồ sơ cũ chưa có thời điểm lựa chọn sẽ chọn một lần. Vai trò đã lưu không thể đổi trong ứng dụng.

## Đăng nhập, đăng ký và khôi phục mật khẩu

1. Trong `.env` của backend, đặt `RECALLAI_SUPABASE_URL` và `RECALLAI_SUPABASE_PUBLISHABLE_KEY` theo cùng project Supabase với `RECALLAI_DATABASE_URL`. Khởi động lại FastAPI sau khi chỉnh cấu hình.
2. Bật email/password trong Supabase Auth. Nếu dùng xác nhận email, đặt **Site URL** về URL của Flutter Web. Người dùng mở email xác nhận rồi quay lại đăng nhập. [Supabase Password Auth](https://supabase.com/docs/guides/auth/passwords)
3. Bật **Custom SMTP** trước nếu project Supabase thuộc gói Free, được tạo từ ngày 03/06/2026 và đang dùng dịch vụ gửi mặc định. Trường hợp này Supabase dùng mẫu mặc định cho email xác thực. **Custom SMTP** cũng là nơi đặt tên người gửi RecallAI và địa chỉ thuộc tên miền đã xác minh với nhà cung cấp email. [Giới hạn mẫu email trên gói Free](https://supabase.com/changelog/46599-changes-to-email-template-customisation-on-free-tier) · [Cấu hình SMTP](https://supabase.com/docs/guides/auth/auth-smtp)
4. Trong **Authentication → Email Templates** của đúng project Supabase, đặt **Subject** và dán toàn bộ HTML của từng mẫu vào **Body** rồi lưu. Kiểm tra bằng email được gửi sau khi lưu cấu hình.

   | Mẫu | Subject | HTML |
   | --- | --- | --- |
   | Confirm sign up | Xác nhận email RecallAI | [confirm-signup.html](supabase/templates/confirm-signup.html) |
   | Reset password | Mã đặt lại mật khẩu RecallAI | [reset-password.html](supabase/templates/reset-password.html) |

   Mẫu xác nhận dùng `{{ .ConfirmationURL }}`. Mẫu khôi phục dùng `{{ .Token }}` để người dùng nhập mã trong Flutter. Các file HTML trong repo là bản để dán vào dashboard của project hosted. [Mẫu email Supabase](https://supabase.com/docs/guides/auth/auth-email-templates)

Chạy Flutter Web từ `frontend/flutter_app/`. Đặt `RECALLAI_CORS_ORIGINS=["http://localhost:3000"]` trong backend `.env`.

```powershell
flutter run -d chrome --web-port 3000 --dart-define=RECALLAI_API_URL=http://127.0.0.1:8000
```

Với Android Emulator, dùng `--dart-define=RECALLAI_API_URL=http://10.0.2.2:8000` ở bản debug. Bản phát hành dùng URL HTTPS. Ứng dụng lưu phiên đăng nhập trong bộ nhớ trong lúc chạy.

## Đăng nhập bằng Google trên Android

1. Trong Google Cloud, cấu hình màn hình đồng ý OAuth cho RecallAI. Nếu dự án đang ở chế độ **Testing**, thêm tài khoản Google dùng để test vào danh sách **Test users**. [Google Auth Platform](https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification)
2. Tạo một OAuth client loại **Android** với package `vn.recallai.recallai_frontend` và SHA-1 của chứng chỉ ký APK. Lấy SHA-1 bằng `.\gradlew.bat :app:signingReport` từ `frontend/flutter_app/android/`. Khi đổi keystore, đăng ký SHA-1 của bản mới.
3. Tạo một OAuth client loại **Web application** trong cùng Google Cloud project. Thêm **Callback URL** mà Supabase hiển thị cho Google vào **Authorized redirect URIs**.
4. Trong Supabase **Authentication → Sign In / Providers → Google**, bật Google và nhập **Client ID** cùng **Client Secret** của OAuth client loại Web. Giữ **Skip nonce check** ở trạng thái tắt. [Đăng nhập Google với Supabase](https://supabase.com/docs/guides/auth/social-sign-in/auth-google)
5. Đặt `RECALLAI_GOOGLE_WEB_CLIENT_ID` trong `.env` của backend bằng **Web Client ID**, rồi khởi động lại FastAPI. Mở bản Android mới và bấm **Tiếp tục với Google**. App lấy client ID công khai qua API. Client Secret nằm trong cấu hình Supabase.

Credential Manager trả ID token cho Flutter. FastAPI gửi token và nonce sang Supabase để xác thực rồi tạo hồ sơ trong `recallai.users` theo cùng luồng đăng nhập email. Các bản Web và desktop hiện dùng xác thực email.

## Kiểm tra và đóng gói

Chạy từ `backend/recallai/` sau khi cài nhóm `dev`.

```powershell
.\.venv\Scripts\python.exe -m ruff check .
.\.venv\Scripts\python.exe -m pytest
.\.venv\Scripts\python.exe -m build
```

Các test kiểm tra endpoint health, CORS, cấu hình kết nối và dependency cung cấp session. Lệnh build tạo wheel và bản phân phối mã nguồn trong `dist/`.

## Luồng triển khai đầu tiên

1. Nhận PDF hoặc Word và lưu văn bản đã trích xuất kèm số trang hoặc tên mục.
2. Sinh quiz bằng Gemini từ các đoạn đã lưu. Xác thực đáp án và mã đoạn nguồn trước khi hiển thị.
3. Lưu bài làm, chấm điểm và trả câu sai kèm giải thích để ôn lại.
