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
