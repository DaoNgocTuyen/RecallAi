# RecallAI — chuyển giao giao diện Figma

```text
frontend/
  flutter_app/       # Frontend chính: Flutter / Dart
  react_reference/   # Bản React/Vite đã có, giữ riêng để tham khảo
backend/
  recallai/          # Dành cho bạn tự code backend RecallAI sau
recallai-design/     # Tài liệu thiết kế đã có
```

Chạy giao diện:

```powershell
cd frontend/flutter_app
flutter pub get
flutter run -d chrome
```

Hướng dẫn và danh sách màn hình: [frontend/flutter_app/README.md](frontend/flutter_app/README.md).

## Module nhập đề PDF / ảnh

Đã có luồng Datalab → JSON → xem/sửa/xác nhận → làm bài trắc nghiệm.
Frontend nằm riêng tại `frontend/flutter_app/lib/features/exam_import/`, backend
tại `backend/recallai/app/features/exam_import/`. Route `/exam-import`.
Xem [hướng dẫn chạy, cấu trúc file và giới hạn bản thử nghiệm](docs/EXAM_IMPORT.md).

Thiết kế gốc: [RecallAI trên Figma](https://www.figma.com/design/jtdPE6oTE3hNoAOn3FTbOS/Untitled?node-id=0-1).

