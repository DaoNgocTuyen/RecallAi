import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../design/recall_theme.dart';
import '../../models/demo_store.dart';
import '../../widgets/recall_widgets.dart';
import 'models/imported_exam.dart';
import 'screens/exam_review.dart';
import 'screens/imported_exam_attempt.dart';
import 'services/exam_import_api.dart';
import 'services/exam_geometry_pipeline.dart';

/// Entry point: /exam-import. State is intentionally local to this module.
class ExamImportScreen extends StatefulWidget {
  const ExamImportScreen({
    super.key,
    this.api = const ExamImportApi(),
    this.initialExam,
  });
  final ExamImportApi api;
  final ImportedExam? initialExam;
  @override
  State<ExamImportScreen> createState() => _ExamImportScreenState();
}

class _ExamImportScreenState extends State<ExamImportScreen> {
  late ImportedExam? exam = widget.initialExam;
  XFile? file;
  bool busy = false, attempting = false;
  String? error;
  String? progress;
  static const maxBytes = 25 * 1024 * 1024;
  Future<void> _pick() async {
    try {
      final selected = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Đề PDF hoặc ảnh',
            extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
          ),
        ],
      );
      if (selected == null || !mounted) return;
      if (await selected.length() > maxBytes) {
        if (mounted) {
          setState(() => error = 'Tệp vượt quá 25 MB. Hãy chọn tệp nhỏ hơn.');
        }
        return;
      }
      if (mounted) {
        setState(() {
          file = selected;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Không mở được tệp. Hãy chọn lại.');
    }
  }

  Future<void> _extract() async {
    if (file == null || busy) return;
    setState(() {
      busy = true;
      error = null;
      progress = null;
    });
    try {
      if (!await widget.api.configured()) {
        throw const ExamImportFailure(
          'Backend chưa cấu hình Datalab. Thêm RECALLAI_DATALAB_API_KEY rồi khởi động lại backend.',
        );
      }
      final bytes = await file!.readAsBytes();
      if (bytes.length > maxBytes) {
        throw const ExamImportFailure('Tệp vượt quá 25 MB.');
      }
      final result = await widget.api.extract(file!.name, bytes);
      await rebuildExamFigures(
        result,
        widget.api,
        shouldContinue: () => mounted,
        onProgress: (completed, total) {
          if (mounted) {
            setState(
              () => progress = completed < total
                  ? 'Đã đọc đề. Đang dựng SVG cho hình ${completed + 1}/$total…'
                  : 'Đã xử lý $total hình. Đang mở phần đối chiếu…',
            );
          }
        },
      );
      if (mounted) setState(() => exam = result);
    } on ExamImportFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Không đọc được tệp. Hãy chọn lại.');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  Future<void> _sample() async {
    final source = await rootBundle.loadString(
      'assets/exam_import/sample_exam.json',
    );
    if (mounted) {
      setState(() {
        exam = ImportedExam.fromJson(
          jsonDecode(source) as Map<String, dynamic>,
        );
        error = null;
      });
    }
  }

  Future<void> _json() => recallDialog(
    context,
    'JSON của đề',
    SelectableText(const JsonEncoder.withIndent('  ').convert(exam!.toJson())),
    actions: [
      RecallButton(
        'Sao chép JSON',
        onPressed: () async {
          await Clipboard.setData(
            ClipboardData(text: jsonEncode(exam!.toJson())),
          );
          if (mounted) feedback(context, 'Đã sao chép JSON của đề.');
        },
      ),
    ],
  );
  Future<void> _reset() async {
    final confirmed = await recallDialog<bool>(
      context,
      'Nhập đề khác?',
      const Text(
        'Đề và các chỉnh sửa hiện tại sẽ bị xóa khỏi phiên này. Bạn có thể sao chép JSON trước khi tiếp tục.',
      ),
      actions: [
        RecallButton(
          'Nhập đề khác',
          onPressed: () => Navigator.pop(context, true),
        ),
        RecallButton(
          'Giữ đề hiện tại',
          outlined: true,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    );
    if (confirmed == true && mounted) {
      setState(() {
        exam = null;
        error = null;
        file = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (attempting && exam != null) {
      return ImportedExamAttempt(
        exam: exam!,
        onBack: () => setState(() => attempting = false),
      );
    }
    return AppShell(
      title: 'Nhập đề từ PDF / ảnh',
      teacher: DemoScope.of(context).teacher,
      active: DemoScope.of(context).teacher ? 3 : 2,
      child: exam == null
          ? _upload()
          : ExamReview(
              api: widget.api,
              exam: exam!,
              onChanged: () => setState(() {}),
              onStart: () => setState(() => attempting = true),
              onReset: _reset,
              onJson: _json,
            ),
    );
  }

  Widget _upload() => VStack([
    const SectionTitle('Biến đề có sẵn thành bài làm tương tác', large: true),
    const Text(
      'Chọn PDF hoặc ảnh chụp đề trắc nghiệm. Xem lại câu hỏi, '
      'công thức và hình trước khi bắt đầu làm bài.',
    ),
    RecallCard(
      child: VStack([
        const Icon(
          Icons.document_scanner_outlined,
          size: 44,
          color: RecallColors.green,
        ),
        SectionTitle(file?.name ?? 'Chọn đề từ thiết bị'),
        const Muted('PDF, PNG, JPG, WebP · Tối đa 25 MB · Đọc 6 trang đầu'),
        ActionGroup([
          RecallButton(
            file == null ? 'Chọn PDF / ảnh' : 'Đổi tệp',
            outlined: true,
            onPressed: busy ? null : _pick,
          ),
          RecallButton(
            busy
                ? (progress == null ? 'Đang đọc đề…' : 'Đang dựng hình…')
                : 'Đọc đề bằng Datalab',
            onPressed: busy || file == null ? null : _extract,
          ),
        ]),
        if (busy) ...[
          const LinearProgressIndicator(),
          Text(
            progress ??
                'Đang tách câu hỏi, lựa chọn và hình. Tài liệu nhiều chi tiết có thể mất vài phút.',
          ),
        ],
        if (error != null)
          Text(error!, style: const TextStyle(color: RecallColors.error)),
      ], gap: 20),
    ),
    const SectionTitle('Sau khi đọc đề'),
    const Text(
      'Kiểm tra nội dung và chọn đáp án đúng nếu đề chưa có bảng đáp án. '
      'Dấu khoanh hoặc tick trên ảnh không được coi là đáp án chính thức.',
    ),
    const Muted(
      'Tệp được gửi đến Datalab khi bạn bấm Đọc đề; hình trích xuất và ngữ cảnh câu được gửi tới Vision để dựng SVG. '
      'Bản thử nghiệm giữ đề và bài làm trong bộ nhớ; tải lại trang sẽ xóa phiên.',
    ),
    TextButton.icon(
      onPressed: busy ? null : _sample,
      icon: const Icon(Icons.preview_outlined),
      label: const Text('Thử đề mẫu có công thức, bảng và hình'),
    ),
  ], gap: 24);
}
