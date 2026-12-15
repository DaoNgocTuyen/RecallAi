import 'dart:convert';
import 'package:http/http.dart' as http;
import '../exam_import/models/imported_exam.dart';

class BankFailure implements Exception {
  const BankFailure(this.message);
  final String message;
}

typedef BankEntry = ({ImportedQuestion question, String topic, String source});
typedef BankSummary = ({
  String id,
  String preview,
  String source,
  String topic,
  bool answered,
});

class BankApi {
  const BankApi(
    this.token, {
    this.baseUrl = const String.fromEnvironment('RECALLAI_API_URL'),
    this.client,
  });
  final String token, baseUrl;
  final http.Client? client;

  Future<T> _request<T>(
    String method, {
    required T Function(Map<String, dynamic>) decode,
    String id = '',
    Map<String, String>? query,
    Object? body,
  }) async {
    final base = Uri.tryParse(baseUrl);
    if (base == null ||
        !base.hasAuthority ||
        !['http', 'https'].contains(base.scheme)) {
      throw const BankFailure('Chưa cấu hình máy chủ ngân hàng câu hỏi.');
    }
    final connection = client ?? http.Client();
    try {
      final uri = Uri.parse(
        '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/api/v1/question-bank${id.isEmpty ? '' : '/$id'}',
      ).replace(queryParameters: query);
      final request = http.Request(method, uri);
      request.headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.bodyBytes = utf8.encode(jsonEncode(body));
      }
      final response = await connection
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw BankFailure(switch (response.statusCode) {
          401 => 'Phiên đã hết hạn. Hãy đăng nhập lại.',
          403 => 'Hãy chọn vai trò cho tài khoản trước khi lưu.',
          404 => 'Câu hỏi không còn trong ngân hàng. Hãy tải lại danh sách.',
          409 => 'Câu hỏi này đã có trong ngân hàng.',
          422 => 'Kiểm tra nội dung, hình và các lựa chọn của câu hỏi.',
          _ => 'Ngân hàng câu hỏi tạm thời chưa khả dụng. Hãy thử lại.',
        });
      }
      if (response.statusCode == 204) return decode({});
      return decode(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } on BankFailure {
      rethrow;
    } on FormatException {
      throw const BankFailure('Phản hồi từ ngân hàng câu hỏi không hợp lệ.');
    } on TypeError {
      throw const BankFailure('Phản hồi từ ngân hàng câu hỏi không hợp lệ.');
    } catch (_) {
      throw const BankFailure(
        'Không kết nối được ngân hàng câu hỏi. Hãy thử lại.',
      );
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<({List<BankSummary> items, int total})> list(
    String query,
    bool? answered,
    int offset,
  ) => _request(
    'GET',
    query: {
      'q': query,
      'offset': '$offset',
      if (answered != null) 'answered': '$answered',
    },
    decode: (data) => (
      total: data['total'] as int,
      items: [
        for (final row in data['items'] as List)
          (
            id: row['id'] as String,
            preview: row['preview'] as String,
            topic: row['topic'] as String,
            source: row['source'] as String,
            answered: row['has_answer'] as bool,
          ),
      ],
    ),
  );

  Future<BankEntry> get(String id) => _request(
    'GET',
    id: id,
    decode: (row) => (
      source: row['source'] as String,
      topic: row['topic'] as String,
      question: ImportedQuestion.fromJson(
        row['question'] as Map<String, dynamic>,
      ),
    ),
  );

  Map<String, dynamic> _encode(BankEntry entry) => {
    'source': entry.source,
    'topic': entry.topic,
    'question': entry.question.toJson(),
  };
  Future<({int added, int duplicates})> save(List<BankEntry> entries) =>
      _request(
        'POST',
        body: {'items': entries.map(_encode).toList()},
        decode: (result) => (
          added: result['added'] as int,
          duplicates: result['duplicates'] as int,
        ),
      );

  Future<void> update(BankEntry entry) async {
    await _request<void>(
      'PUT',
      id: entry.question.id,
      body: _encode(entry),
      decode: (_) {},
    );
  }

  Future<void> remove(String id) async {
    await _request<void>('DELETE', id: id, decode: (_) {});
  }
}
