import 'package:flutter/material.dart';

import '../features/classroom/classroom_api.dart';
import '../features/classroom/classroom_screen.dart';
import '../features/classroom/exam_bank_screen.dart';
import '../features/classroom/flashcard_screen.dart';
import '../services/auth_api.dart';
import '../features/question_bank/bank_api.dart';
import '../features/question_bank/question_bank_screen.dart';
import '../widgets/recall_widgets.dart';
import 'account_dashboard.dart';

/// Signed-in workspace. Prototype screens and fixtures stay on demo routes.
class AccountWorkspaceScreen extends StatelessWidget {
  const AccountWorkspaceScreen({
    super.key,
    required this.path,
    required this.session,
    this.authApi = const AuthApi(),
  });

  final String path;
  final AuthSession session;
  final AuthApi authApi;

  @override
  Widget build(BuildContext context) {
    final teacher = session.workspace == AccountWorkspace.teacher;
    final section = path.split('/').last;
    if (section == 'dashboard') {
      return AccountDashboard(teacher: teacher, name: session.fullName);
    }
    final classroomApi = ClassroomApi(
      session.accessToken,
      authApi.baseUrl,
      authApi.client,
    );
    if (const {'classes', 'classroom', 'join'}.contains(section) ||
        (teacher &&
            const {'grading', 'assign', 'recommendations'}.contains(section))) {
      return ClassroomScreen(api: classroomApi, teacher: teacher);
    }
    if (teacher &&
        const {'exams', 'quizzes', 'builder', 'editor'}.contains(section)) {
      return ExamBankScreen(api: classroomApi);
    }
    if (!teacher &&
        const {
          'assignments',
          'assigned-quiz',
          'assigned-results',
        }.contains(section)) {
      return ClassroomScreen(
        api: classroomApi,
        teacher: false,
        assignmentsOnly: true,
      );
    }
    if (!teacher && const {'decks', 'flashcards'}.contains(section)) {
      return FlashcardDeckScreen(api: classroomApi);
    }
    if (!teacher && const {'analytics', 'weak-topics'}.contains(section)) {
      return LearningInsightsScreen(api: classroomApi);
    }
    if (section == 'questions' || section == 'edit') {
      return QuestionBankScreen(
        teacher: teacher,
        api: BankApi(
          session.accessToken,
          baseUrl: authApi.baseUrl,
          client: authApi.client,
        ),
      );
    }
    final (title, active, emptyTitle, description) = switch (section) {
      'documents' => (
        'Thư viện tài liệu',
        1,
        'Chưa có tài liệu',
        'Bản MVP chưa lưu tài liệu. Bạn vẫn có thể nhập đề PDF hoặc ảnh và lưu các câu đã chọn vào ngân hàng.',
      ),
      'studio' || 'upload' || 'processing' || 'generate' => (
        teacher ? 'Soạn và nhập câu hỏi' : 'Luyện tập',
        2,
        'Chưa có nguồn học liệu',
        'Nhập đề mới hoặc chọn câu hỏi đã lưu trong ngân hàng để luyện tập.',
      ),
      'decks' || 'flashcards' => (
        'Bộ thẻ ghi nhớ',
        3,
        'Chưa có flashcard',
        'Bản MVP chưa hỗ trợ tạo hoặc lưu flashcard.',
      ),
      'review' => (
        'Lịch ôn tập',
        4,
        'Chưa có lịch ôn tập',
        'Bản MVP chưa hỗ trợ lên lịch ôn tập.',
      ),
      'planner' || 'daily' => (
        'Kế hoạch ôn thi',
        6,
        'Chưa có kế hoạch ôn thi',
        'Bản MVP chưa hỗ trợ lập kế hoạch ôn thi.',
      ),
      'analytics' || 'weak-topics' => (
        'Thống kê học tập',
        5,
        'Chưa có thống kê',
        'Bản MVP hiển thị kết quả ngay sau mỗi lượt làm bài, nhưng chưa lưu lịch sử hoặc tổng hợp thống kê.',
      ),
      'classes' || 'classroom' || 'join' => (
        teacher ? 'Quản lý lớp học' : 'Lớp học của tôi',
        teacher ? 1 : 7,
        'Chưa có lớp học',
        'Bản MVP chưa hỗ trợ tạo hoặc tham gia lớp học.',
      ),
      'assignments' || 'assigned-quiz' || 'assigned-results' => (
        'Bài kiểm tra được giao',
        7,
        'Chưa có bài kiểm tra được giao',
        'Bản MVP chưa hỗ trợ giao bài kiểm tra hoặc nhận bài từ lớp.',
      ),
      'grading' => (
        'Chấm điểm',
        4,
        'Chưa có bài làm để chấm',
        'Bản MVP chỉ chấm điểm lượt luyện tập ngay khi nộp, chưa thu bài của học sinh.',
      ),
      'recommendations' => (
        'Đề xuất ôn tập',
        6,
        'Chưa có đề xuất',
        'Bản MVP chưa tạo đề xuất ôn tập cá nhân.',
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
        'Bản MVP chưa hỗ trợ tạo và giao bài kiểm tra. Bạn có thể mở ngân hàng câu hỏi để luyện tập.',
      ),
    };

    const importSections = {
      'documents',
      'upload',
      'studio',
      'processing',
      'generate',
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
            ? ActionGroup([
                RecallButton(
                  'Nhập đề từ PDF / ảnh',
                  leading: const Icon(
                    Icons.document_scanner_outlined,
                    size: 20,
                  ),
                  onPressed: () => go(context, '/exam-import'),
                ),
                if (const {
                  'studio',
                  'generate',
                  'upload',
                  'processing',
                  'quizzes',
                }.contains(section))
                  RecallButton(
                    'Mở ngân hàng câu hỏi',
                    outlined: true,
                    onPressed: () => go(
                      context,
                      teacher ? '/teacher/questions' : '/student/questions',
                    ),
                  ),
              ])
            : null,
      ),
    );
  }
}
