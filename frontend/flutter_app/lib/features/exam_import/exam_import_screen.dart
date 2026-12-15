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
    this.allowSample = true,
  });
  final ExamImportApi api;
  final ImportedExam? initialExam;
  final bool allowSample;
  @override
  State<ExamImportScreen> createState() => _ExamImportScreenState();
}

class _ExamImportScreenState extends State<ExamImportScreen> {
  late ImportedExam? exam = widget.initialExam;
  XFile? file;
  bool busy = false, attempting = false, picking = false;
  String? error;
  bool geometryAvailable = true, buildingGeometry = false, showGeometryTools = false;
  static const maxBytes = 25 * 1024 * 1024;
  Future<void> _pick() async {
    if (picking || busy) return;
    setState(() => picking = true);
    try {
      final selected = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Đề PDF hoặc ảnh',
            extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
            mimeTypes: [
              'application/pdf',
              'image/png',
              'image/jpeg',
              'image/webp',
            ],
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
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> _extract() async {
    final selected = file;
    if (selected == null || busy || picking) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final status = await widget.api.status();
      if (!mounted) return;
      if (!status.datalab) {
        throw const ExamImportFailure(
          'Backend chưa cấu hình Datalab. Thêm RECALLAI_DATALAB_API_KEY rồi khởi động lại backend.',
        );
      }
      final length = await selected.length();
      if (!mounted) return;
      if (length > maxBytes) {
        throw const ExamImportFailure('Tệp vượt quá 25 MB.');
      }
      if (length == 0) {
        throw const ExamImportFailure('Tệp đang trống. Hãy chọn lại.');
      }
      final result = await widget.api.extract(
        selected.name,
        selected.openRead(),
        length,
      );
      if (mounted) {
        setState(() {
          exam = result;
          geometryAvailable = status.geometry;
        });
      }
    } on ExamImportFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Không đọc được tệp. Hãy chọn lại.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _buildGeometry() async {
    final currentExam = exam;
    if (currentExam == null || buildingGeometry) return;
    setState(() => buildingGeometry = true);
    try {
      await rebuildExamFigures(
        currentExam,
        widget.api,
        shouldContinue: () => mounted && identical(exam, currentExam),
      );
    } finally {
      if (mounted && identical(exam, currentExam)) {
        setState(() {
          buildingGeometry = false;
          showGeometryTools = true;
        });
      }
    }
  }

  Future<void> _sample() async {
    final source = await rootBundle.loadString(
      'assets/exam_import/sample_exam.json',
    );
    if (mounted && widget.allowSample && DemoScope.of(context).isDemo) {
      setState(() {
        exam = ImportedExam.fromJson(
          jsonDecode(source) as Map<String, dynamic>,
        );
        error = null;
        geometryAvailable = true;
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
        'Đề hiện tại sẽ bị xóa khỏi phiên này. Bạn có thể sao chép JSON trước khi tiếp tục.',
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
        buildingGeometry = false;
        showGeometryTools = false;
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
              showGeometryTools: showGeometryTools,
              buildingGeometry: buildingGeometry,
              onBuildGeometry:
                  geometryAvailable && exam!.hasFigures && !showGeometryTools
                  ? _buildGeometry
                  : null,
              onStart: () => setState(() => attempting = true),
              onReset: _reset,
              onJson: _json,
            ),
    );
  }

  Widget _upload() => VStack([
    const SectionTitle('Biến đề có sẵn thành bài làm tương tác', large: true),
    const Text(
      'Chọn PDF hoặc ảnh chụp đề trắc nghiệm để xem danh sách câu hỏi và làm bài.',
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
            onPressed: busy || picking ? null : _pick,
          ),
          RecallButton(
            busy ? 'Đang đọc đề…' : 'Đọc đề bằng Datalab',
            onPressed: busy || picking || file == null ? null : _extract,
          ),
        ]),
        if (busy) ...[
          const LinearProgressIndicator(),
          const Text(
            'Đang tách câu hỏi, lựa chọn và hình. Tài liệu nhiều chi tiết có thể mất vài phút.',
          ),
        ],
        if (error != null)
          Text(error!, style: const TextStyle(color: RecallColors.error)),
      ], gap: 20),
    ),
    Muted(
      DemoScope.of(context).isDemo
          ? 'Tệp được gửi đến Datalab khi bạn bấm Đọc đề. '
              'Đề và bài làm chỉ được giữ trong phiên hiện tại.'
          : 'Khi bạn bấm Đọc đề, tệp sẽ được gửi đến Datalab. '
              'Chỉ những câu bạn chọn lưu vào ngân hàng mới được giữ lại trong tài khoản.',
    ),
    if (widget.allowSample && DemoScope.of(context).isDemo)
      TextButton.icon(
        onPressed: busy || picking ? null : _sample,
        icon: const Icon(Icons.preview_outlined),
        label: const Text('Thử đề mẫu có công thức, bảng và hình'),
      ),
  ], gap: 24);
}
