import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

typedef Data = Map<String, dynamic>;

extension FieldValues on Data {
  String str(String key, [String fallback = '']) =>
      this[key] is String ? this[key] as String : fallback;
  int integer(String key, [int fallback = 0]) =>
      this[key] is int ? this[key] as int : fallback;
  Data object(String key) => this[key] is Data ? this[key] as Data : {};
  List<Data> rows(String key) =>
      this[key] is List ? (this[key] as List).whereType<Data>().toList() : [];
}

class ClassroomFailure implements Exception {
  const ClassroomFailure(this.status, this.code, [this.data = const {}]);
  final int status;
  final String code;
  final Data data;

  String get message => switch (code) {
    'api_not_configured' => 'Chưa cấu hình máy chủ RecallAI.',
    'network' => 'Không kết nối được máy chủ. Vui lòng thử lại.',
    'invalid_response' => 'Máy chủ trả dữ liệu không hợp lệ.',
    'workspace_required' => 'Chọn vai trò phù hợp trước khi tiếp tục.',
    'email_not_verified' ||
    'verified_email_required' => 'Xác minh email đăng nhập để thấy lời mời.',
    'invite_inactive' => 'Lời mời đã hết hạn hoặc không còn hiệu lực.',
    'stale_revision' =>
      'Dữ liệu đã đổi ở một phiên khác. Hãy đối chiếu trước khi lưu lại.',
    'missing_answer_keys' =>
      'Còn câu chưa có đáp án xác nhận. Sửa đề hoặc chỉ chọn các câu có đáp án.',
    'empty_classroom' ||
    'no_recipients' => 'Lớp chưa có thành viên được nhận bài.',
    'result_unpublished' => 'Giáo viên chưa công bố kết quả.',
    'assignment_not_open' || 'not_open' => 'Bài chưa mở.',
    'assignment_closed' || 'assignment_expired' || 'attempt_expired' =>
      'Bài đã đóng hoặc hết hạn. Bài chưa nộp sẽ không tự nộp.',
    'assignment_not_closed' =>
      'Cần đóng bài hoặc chờ hết hạn trước khi công bố.',
    'attempt_already_submitted' =>
      'Bài đã được nộp. Không thể thay đổi đáp án.',
    _ => switch (status) {
      401 => 'Phiên đăng nhập đã hết. Hãy đăng nhập lại.',
      403 => 'Bạn không có quyền thực hiện thao tác này.',
      404 => 'Nội dung không còn tồn tại hoặc bạn không có quyền truy cập.',
      409 => 'Trạng thái đã thay đổi. Tải lại để xem thông tin mới nhất.',
      422 => 'Thông tin chưa hợp lệ. Kiểm tra lại nội dung và thời gian.',
      _ => 'Máy chủ chưa xử lý được yêu cầu. Hãy thử lại.',
    },
  };
}

class ClassroomApi {
  const ClassroomApi(this.token, this.baseUrl, [this.client]);

  final String token, baseUrl;
  final http.Client? client;

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme)) {
      throw const ClassroomFailure(0, 'api_not_configured');
    }
    return Uri.parse(
      '${baseUrl.trim().replaceFirst(RegExp(r'/+$'), '')}/api/v1$path',
    ).replace(queryParameters: query);
  }

  Future<Data> request(
    String method,
    String path, {
    Data? body,
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final request = http.Request(method, _uri(path, query));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    return _send(request, timeout: timeout);
  }

  Future<Data> multipart(
    String path, {
    required Map<String, String> fields,
    http.MultipartFile? file,
    required Duration timeout,
  }) async {
    final request = http.MultipartRequest('POST', _uri(path))
      ..fields.addAll(fields);
    if (file != null) request.files.add(file);
    return _send(request, timeout: timeout);
  }

  Future<Data> _send(
    http.BaseRequest request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final connection = client ?? http.Client();
    try {
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';
      final response = await connection
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      Data data = {};
      if (response.bodyBytes.isNotEmpty) {
        try {
          final parsed = jsonDecode(utf8.decode(response.bodyBytes));
          if (parsed is Data) {
            data = parsed;
          } else if (response.statusCode >= 200 && response.statusCode < 300) {
            throw const ClassroomFailure(0, 'invalid_response');
          }
        } on FormatException {
          if (response.statusCode >= 200 && response.statusCode < 300) {
            throw const ClassroomFailure(0, 'invalid_response');
          }
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = data['detail'];
        throw ClassroomFailure(
          response.statusCode,
          detail is Data
              ? detail.str('code')
              : detail is String
              ? detail
              : '',
          detail is Data ? {...data, ...detail} : data,
        );
      }
      return data;
    } on ClassroomFailure {
      rethrow;
    } on Exception {
      throw const ClassroomFailure(0, 'network');
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<Data> get(String path) => request('GET', path);
  Future<Data> post(String path, [Data? body]) =>
      request('POST', path, body: body);
  Future<Data> put(String path, Data body) => request('PUT', path, body: body);
  Future<Data> delete(String path) => request('DELETE', path);

  Future<List<Data>> list(
    String path, {
    Map<String, String> query = const {},
  }) async {
    final rows = <Data>[];
    var offset = 0;
    do {
      final page = await request(
        'GET',
        path,
        query: {...query, 'limit': '50', 'offset': '$offset'},
      );
      if (page['items'] is! List) {
        throw const ClassroomFailure(0, 'invalid_response');
      }
      final items = page.rows('items');
      rows.addAll(items);
      offset += items.length;
      if (items.isEmpty || offset >= page.integer('total', offset)) break;
    } while (true);
    return rows;
  }
}

String publishKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
