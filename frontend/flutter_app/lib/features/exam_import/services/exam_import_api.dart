import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/imported_exam.dart';

class ExamImportFailure implements Exception {
  const ExamImportFailure(this.message);
  final String message;
}

class ExamImportApi {
  const ExamImportApi({
    this.baseUrl = const String.fromEnvironment('RECALLAI_API_URL'),
    this.client,
  });
  final String baseUrl;
  final http.Client? client;
  Uri _uri(String path) {
    final uri = Uri.tryParse(
      '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/api/v1/exam-import/$path',
    );
    if (baseUrl.isEmpty ||
        uri == null ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme)) {
      throw const ExamImportFailure(
        'Chưa cấu hình API. Chạy app với RECALLAI_API_URL trỏ tới backend.',
      );
    }
    return uri;
  }

  Future<bool> configured() async {
    final connection = client ?? http.Client();
    try {
      final response = await connection
          .get(_uri('status'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      return (jsonDecode(response.body) as Map)['configured'] == true;
    } on ExamImportFailure {
      rethrow;
    } catch (_) {
      throw const ExamImportFailure(
        'Chưa kết nối được backend. Kiểm tra máy chủ rồi thử lại.',
      );
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<ImportedExam> extract(String name, Uint8List bytes) async {
    final connection = client ?? http.Client();
    try {
      final request = http.MultipartRequest(
        'POST',
        _uri('extract'),
      )..files.add(http.MultipartFile.fromBytes('file', bytes, filename: name));
      final response = await (() async {
        final streamed = await connection.send(request);
        return http.Response.fromStream(streamed);
      })().timeout(const Duration(minutes: 11));
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        throw ExamImportFailure(
          _errors[json['detail']] ??
              'Không đọc được đề. Hãy thử ảnh rõ hơn hoặc tệp ít trang hơn.',
        );
      }
      return ImportedExam.fromJson(json);
    } on ExamImportFailure {
      rethrow;
    } on TimeoutException {
      throw const ExamImportFailure(
        'Đọc đề quá lâu. Thử tệp nhỏ hơn hoặc ít trang hơn.',
      );
    } catch (_) {
      throw const ExamImportFailure(
        'Kết nối bị gián đoạn hoặc phản hồi chưa hợp lệ. Hãy thử lại.',
      );
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<Map<String, dynamic>> rebuildGeometry(String image, String context) =>
      _geometryPost('rebuild', {'image': image, 'context': context});

  Future<Map<String, dynamic>> renderGeometry(Map<String, dynamic> spec) =>
      _geometryPost('render', spec);

  Future<Map<String, dynamic>> _geometryPost(
    String action,
    Map<String, dynamic> body,
  ) async {
    final connection = client ?? http.Client();
    try {
      final response = await connection
          .post(
            _uri('geometry/$action'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 120));
      final result =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        throw ExamImportFailure(
          _errors[result['detail']] ??
              'Dữ liệu hình chưa hợp lệ. Kiểm tra lại các điểm và đường.',
        );
      }
      return result;
    } on ExamImportFailure {
      rethrow;
    } on TimeoutException {
      throw const ExamImportFailure('Dựng hình quá lâu. Hãy thử lại.');
    } catch (_) {
      throw const ExamImportFailure(
        'Không kết nối được bộ dựng hình. Hãy thử lại.',
      );
    } finally {
      if (client == null) connection.close();
    }
  }

  static const _errors = {
    'geometry_not_configured':
        'Chưa cấu hình model dựng hình. Backend cần RECALLAI_GEOMETRY_API_KEY.',
    'geometry_configuration':
        'Khóa model dựng hình chưa hợp lệ. Kiểm tra cấu hình backend.',
    'geometry_limit':
        'Dịch vụ dựng hình đang giới hạn lượt. Chờ một lúc rồi thử lại.',
    'geometry_unsupported':
        'Chưa nhận diện chắc chắn cấu trúc hình này. Giữ ảnh gốc và thử hình rõ hơn.',
    'geometry_invalid_result':
        'Dữ liệu hình có quan hệ không hợp lệ. Giữ ảnh gốc hoặc sửa dữ liệu hình.',
    'geometry_unavailable':
        'Chưa kết nối được model dựng hình. Hãy thử lại sau.',
    'geometry_timeout': 'Dựng hình quá lâu. Hãy thử lại.',
    'geometry_invalid_image': 'Ảnh hình học chưa hợp lệ hoặc quá lớn.',
    'datalab_not_configured':
        'Backend chưa có khóa Datalab. Cấu hình RECALLAI_DATALAB_API_KEY rồi khởi động lại backend.',
    'datalab_configuration':
        'Khóa Datalab chưa hợp lệ. Kiểm tra cấu hình backend.',
    'datalab_limit':
        'Datalab đã hết lượt hoặc đang giới hạn yêu cầu. Kiểm tra tài khoản rồi thử lại.',
    'datalab_timeout':
        'Datalab xử lý quá lâu. Hãy chia đề thành tệp ít trang hơn.',
    'datalab_unavailable': 'Chưa kết nối được Datalab. Hãy thử lại sau.',
    'import_busy': 'Một đề khác đang được đọc. Chờ hoàn tất rồi thử lại.',
    'no_questions':
        'Chưa tìm thấy câu trắc nghiệm có lựa chọn A/B/C/D. Hãy thử ảnh rõ hơn.',
    'invalid_file':
        'Nội dung tệp không đúng định dạng. Hãy chọn lại PDF hoặc ảnh hợp lệ.',
    'unsupported_file': 'Chỉ nhận PDF, PNG, JPG và WebP.',
    'file_too_large': 'Tệp vượt quá 25 MB.',
    'image_too_large': 'Ảnh quá lớn. Hãy giảm xuống dưới 20 triệu điểm ảnh.',
    'empty_file': 'Tệp đang trống. Hãy chọn lại.',
  };
}
