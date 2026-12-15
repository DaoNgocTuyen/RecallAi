import 'package:file_selector/file_selector.dart';
import 'package:http/http.dart' as http;

import 'classroom_api.dart';

const flashcardDecksPath = '/me/flashcard-decks';
const flashcardLimit = 10;
const descriptionLimit = 1000;
const flashcardMaterial = XTypeGroup(
  label: 'Tài liệu ôn tập',
  extensions: ['pdf', 'txt', 'jpg', 'jpeg', 'png', 'webp'],
  mimeTypes: [
    'application/pdf',
    'text/plain',
    'image/jpeg',
    'image/png',
    'image/webp',
  ],
  uniformTypeIdentifiers: [
    'com.adobe.pdf',
    'public.plain-text',
    'public.jpeg',
    'public.png',
    'org.webmproject.webp',
  ],
);

typedef DraftCard = ({String front, String back});
typedef FlashcardPreview = ({List<DraftCard> cards, bool truncated});

String flashcardError(Object error) {
  if (error is! ClassroomFailure) {
    return 'Không đọc được tài liệu. Hãy chọn lại tệp.';
  }
  return switch (error.code) {
    'missing_material' => 'Nhập chủ đề hoặc chọn một tài liệu để tạo thẻ.',
    'invalid_input' => 'Kiểm tra mô tả và chọn từ 1 đến 10 thẻ.',
    'empty_file' => 'Tệp trống. Hãy chọn tài liệu có nội dung.',
    'file_too_large' => 'Tệp vượt quá 10 MB. Hãy chọn tệp nhỏ hơn.',
    'image_too_large' => 'Ảnh quá lớn. Hãy giảm kích thước ảnh.',
    'unsupported_file' ||
    'invalid_file' => 'Chọn PDF, TXT (UTF-8), JPG, PNG hoặc WebP hợp lệ.',
    'no_text' =>
      'Không đọc được chữ. Thử ảnh rõ hơn hoặc dán nội dung vào ô mô tả.',
    'insufficient_material' =>
      'Chưa đủ nội dung. Hãy chọn ít thẻ hơn hoặc bổ sung tài liệu.',
    'groq_limit' ||
    'datalab_limit' => 'Đã chạm giới hạn lượt dùng. Vui lòng thử lại sau.',
    'generation_busy' ||
    'import_busy' => 'Máy chủ đang bận. Chờ một chút rồi thử lại.',
    'groq_not_configured' || 'groq_configuration' =>
      'Chưa kết nối được Groq. Bạn vẫn có thể tạo thẻ thủ công.',
    'datalab_not_configured' || 'datalab_configuration' =>
      'Chưa bật đọc PDF và ảnh. Dùng tệp TXT hoặc nhập nội dung ôn.',
    'groq_invalid_response' =>
      'AI chưa tạo được bộ thẻ hợp lệ. Hãy điều chỉnh chủ đề hoặc số thẻ.',
    'groq_timeout' ||
    'datalab_timeout' => 'Xử lý quá lâu. Hãy thử với tài liệu ngắn hơn.',
    'groq_unavailable' ||
    'datalab_unavailable' => 'Dịch vụ AI tạm gián đoạn. Vui lòng thử lại sau.',
    'deck_request_conflict' =>
      'Bộ thẻ này đã được lưu. Quay lại danh sách để kiểm tra.',
    _ => error.message,
  };
}

Future<int> checkStudyFile(XFile file) async {
  final extension = file.name.split('.').last.toLowerCase();
  if (!file.name.contains('.') ||
      !flashcardMaterial.extensions!.contains(extension)) {
    throw const ClassroomFailure(415, 'unsupported_file');
  }
  final size = await file.length();
  if (size <= 0) throw const ClassroomFailure(400, 'empty_file');
  if (size > 10 * 1024 * 1024) {
    throw const ClassroomFailure(413, 'file_too_large');
  }
  return size;
}

extension FlashcardGeneration on ClassroomApi {
  Future<FlashcardPreview> generateFlashcards({
    required String description,
    required int count,
    XFile? file,
  }) async {
    final topic = description.trim();
    if (count < 1 ||
        count > flashcardLimit ||
        topic.runes.length > descriptionLimit) {
      throw const ClassroomFailure(422, 'invalid_input');
    }
    if (topic.isEmpty && file == null) {
      throw const ClassroomFailure(422, 'missing_material');
    }
    http.MultipartFile? upload;
    if (file != null) {
      final length = await checkStudyFile(file);
      final ext = file.name.split('.').last.toLowerCase();
      final mime = switch (ext) {
        'pdf' => 'application/pdf',
        'txt' => 'text/plain',
        'jpg' || 'jpeg' => 'image/jpeg',
        _ => 'image/$ext',
      };
      // Only the extension is needed by the parser, not the student's filename.
      upload = http.MultipartFile(
        'file',
        file.openRead(),
        length,
        filename: 'study.$ext',
        contentType: http.MediaType.parse(mime),
      );
    }
    final data = await multipart(
      '$flashcardDecksPath/generate',
      fields: {'count': '$count', if (topic.isNotEmpty) 'description': topic},
      file: upload,
      timeout: const Duration(minutes: 5),
    );
    final cards = [
      for (final item in data.rows('cards'))
        (front: item.str('front').trim(), back: item.str('back').trim()),
    ];
    if (cards.length != count ||
        (data['cards'] as List).length != count ||
        cards.any(
          (c) =>
              [c.front, c.back].any((s) => s.isEmpty || s.runes.length > 2000),
        )) {
      throw const ClassroomFailure(502, 'groq_invalid_response');
    }
    return (cards: cards, truncated: data['source_truncated'] == true);
  }

  Future<Data> saveFlashcardPreview({
    required String name,
    required List<DraftCard> cards,
    required String requestId,
  }) async {
    final deck = await post(flashcardDecksPath, {
      'name': name.trim(),
      'client_request_id': requestId,
      'cards': [
        for (final c in cards) {'front': c.front, 'back': c.back},
      ],
    });
    if (deck.str('id').isEmpty) {
      throw const ClassroomFailure(0, 'invalid_response');
    }
    return deck;
  }
}
