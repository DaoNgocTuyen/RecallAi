import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/features/exam_import/models/imported_exam.dart';
import 'package:recallai_frontend/features/exam_import/services/exam_import_api.dart';
import 'package:recallai_frontend/features/exam_import/services/exam_geometry_pipeline.dart';

void main() {
  test(
    'automatically rebuilds body and choice figures; failures remain visible',
    () async {
      final source = ExamBlock(type: 'image', data: 'source-1');
      final unsupported = ExamBlock(type: 'image', data: 'source-2');
      final exam = ImportedExam.fromJson({
        'id': 'test',
        'title': 'test',
        'source_name': 'test',
        'questions': [
          {'id': 'q1', 'number': 1, 'page': 1, 'blocks': [], 'choices': []},
        ],
      });
      final question = exam.questions.first;
      question.blocks.addAll([
        ExamBlock(type: 'text', text: 'Triangle ABC'),
        source,
      ]);
      question.choices.add(ImportedChoice('A', [unsupported]));
      var calls = 0;
      final api = ExamImportApi(
        baseUrl: 'http://localhost:8010',
        client: MockClient((request) async {
          calls++;
          final body = jsonDecode(request.body);
          expect(body['context'], contains('Triangle ABC'));
          if (body['image'] == 'source-2') {
            return http.Response('{"detail":"geometry_unsupported"}', 422);
          }
          return http.Response(
            jsonEncode({
              'svg': '<svg/>',
              'spec': {'points': []},
              'warnings': [],
            }),
            200,
          );
        }),
      );
      final progress = <String>[];
      await rebuildExamFigures(
        exam,
        api,
        onProgress: (done, total) => progress.add('$done/$total'),
      );
      expect(calls, 2);
      expect(progress, ['0/2', '1/2', '2/2']);
      expect(source.data, 'source-1');
      expect(source.rebuiltSvg, '<svg/>');
      expect(source.useRebuilt, isFalse);
      expect(unsupported.rebuiltSvg, isEmpty);
      expect(unsupported.geometryError, isNotEmpty);
    },
  );
}
