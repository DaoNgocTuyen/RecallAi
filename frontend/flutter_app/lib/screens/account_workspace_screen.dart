import 'package:flutter/material.dart';

import '../services/auth_api.dart';
import '../widgets/recall_widgets.dart';

/// Signed-in workspace. Prototype screens and fixtures stay on demo routes.
class AccountWorkspaceScreen extends StatelessWidget {
  const AccountWorkspaceScreen({
    super.key,
    required this.path,
    required this.session,
  });

  final String path;
  final AuthSession session;

  @override
  Widget build(BuildContext context) {
    final teacher = session.workspace == AccountWorkspace.teacher;
    final section = path.split('/').last;
    final (title, active, emptyTitle, description) = switch (section) {
      'dashboard' => (
        teacher ? 'Tổng quan' : 'Tổng quan học tập',
        0,
        'Xin chào, ${session.fullName}',
        'Nhập đề PDF hoặc ảnh để xem câu hỏi và làm bài ngay trong phiên này.',
      ),
      'documents' => (
        'Thư viện tài liệu',
        1,
        'Chưa có tài liệu',
        'Bạn có thể nhập PDF hoặc ảnh đề thi để làm bài trong phiên này.',
      ),
      'studio' || 'upload' || 'processing' || 'generate' => (
        teacher ? 'Tạo câu hỏi' : 'Luyện tập AI',
        2,
        'Chưa có nguồn học liệu',
        'Chọn PDF hoặc ảnh chụp đề để xem câu hỏi và làm bài trong phiên hiện tại.',
      ),
      'decks' || 'flashcards' => (
        'Bộ thẻ ghi nhớ',
        3,
        'Chưa có flashcard',
        'Các bộ thẻ đã lưu của tài khoản sẽ hiển thị ở đây.',
      ),
      'review' => (
        'Lịch ôn tập',
        4,
        'Chưa có lịch ôn tập',
        'Tài khoản chưa có thẻ nào được lên lịch ôn.',
      ),
      'planner' || 'daily' => (
        'Kế hoạch ôn thi',
        6,
        'Chưa có kế hoạch ôn thi',
        'Tài khoản chưa có kế hoạch hoặc nhiệm vụ học tập.',
      ),
      'analytics' || 'weak-topics' => (
        'Thống kê học tập',
        5,
        'Chưa có thống kê',
        'Tài khoản chưa có kết quả học tập để tổng hợp.',
      ),
      'classes' || 'classroom' || 'join' => (
        teacher ? 'Quản lý lớp học' : 'Lớp học của tôi',
        teacher ? 1 : 7,
        'Chưa có lớp học',
        'Tài khoản chưa có lớp học để hiển thị.',
      ),
      'assignments' || 'assigned-quiz' || 'assigned-results' => (
        'Bài kiểm tra được giao',
        7,
        'Chưa có bài kiểm tra được giao',
        'Tài khoản chưa có bài được giao hoặc kết quả tương ứng.',
      ),
      'questions' || 'edit' => (
        'Ngân hàng câu hỏi',
        2,
        'Chưa có câu hỏi đã lưu',
        'Bạn có thể xem và làm thử các câu từ một đề PDF hoặc ảnh.',
      ),
      'grading' => (
        'Chấm điểm',
        4,
        'Chưa có bài làm để chấm',
        'Tài khoản chưa có bài làm của học sinh.',
      ),
      'recommendations' => (
        'Đề xuất ôn tập',
        6,
        'Chưa có đề xuất',
        'Tài khoản chưa có kết quả học tập để đưa ra đề xuất.',
      ),
      'quiz' || 'results' || 'explanation' => (
        'Bài luyện tập',
        2,
        'Chưa có bài làm',
        'Nhập đề PDF hoặc ảnh để bắt đầu một lượt làm bài.',
      ),
      _ => (
        teacher ? 'Bài kiểm tra' : 'Luyện tập',
        teacher ? 3 : 2,
        'Chưa có bài kiểm tra đã lưu',
        'Bạn có thể nhập đề để xem trước hoặc làm thử trong phiên này.',
      ),
    };

    const importSections = {
      'dashboard',
      'documents',
      'upload',
      'studio',
      'processing',
      'generate',
      'questions',
      'quiz',
      'results',
      'explanation',
      'quizzes',
      'builder',
      'editor',
    };

    return AppShell(
      title: title,
      teacher: teacher,
      active: active,
      child: EmptyPanel(
        emptyTitle,
        description,
        action: importSections.contains(section)
            ? RecallButton(
                'Nhập đề từ PDF / ảnh',
                leading: const Icon(Icons.document_scanner_outlined, size: 20),
                onPressed: () => go(context, '/exam-import'),
              )
            : null,
      ),
    );
  }
}
