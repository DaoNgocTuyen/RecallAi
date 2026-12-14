class ExamBlock {
  ExamBlock({
    required this.type,
    this.text = '',
    this.data = '',
    this.alt = '',
    this.rebuiltSvg = '',
    this.geometry,
    this.useRebuilt = false,
    this.geometryWarnings = const [],
    List<List<String>>? rows,
  }) : rows = rows ?? [];
  final String type, data, alt;
  String rebuiltSvg;
  String? geometryError;
  Map<String, dynamic>? geometry;
  bool useRebuilt;
  List<String> geometryWarnings;
  String text;
  List<List<String>> rows;
  factory ExamBlock.fromJson(Map<String, dynamic> json) => ExamBlock(
    type: json['type'] as String,
    text: json['text'] as String? ?? '',
    data: json['data'] as String? ?? '',
    alt: json['alt'] as String? ?? '',
    rebuiltSvg: json['rebuilt_svg'] as String? ?? '',
    geometry: json['geometry'] as Map<String, dynamic>?,
    useRebuilt: json['use_rebuilt'] == true,
    geometryWarnings: List<String>.from(
      json['geometry_warnings'] as List? ?? [],
    ),
    rows: (json['rows'] as List? ?? [])
        .map((row) => (row as List).map((cell) => cell.toString()).toList())
        .toList(),
  );
  Map<String, dynamic> toJson() => {
    'type': type,
    'text': text,
    if (data.isNotEmpty) 'data': data,
    if (alt.isNotEmpty) 'alt': alt,
    if (rebuiltSvg.isNotEmpty) 'rebuilt_svg': rebuiltSvg,
    if (geometry != null) 'geometry': geometry,
    if (rebuiltSvg.isNotEmpty) 'use_rebuilt': useRebuilt,
    if (geometryWarnings.isNotEmpty) 'geometry_warnings': geometryWarnings,
    if (rows.isNotEmpty) 'rows': rows,
  };
}

class ImportedChoice {
  ImportedChoice(this.id, this.blocks);
  final String id;
  final List<ExamBlock> blocks;
  factory ImportedChoice.fromJson(Map<String, dynamic> json) =>
      ImportedChoice(json['id'] as String, _blocks(json['blocks']));
  Map<String, dynamic> toJson() => {
    'id': id,
    'blocks': blocks.map((b) => b.toJson()).toList(),
  };
}

List<ExamBlock> _blocks(dynamic value) => (value as List)
    .map((b) => ExamBlock.fromJson(Map<String, dynamic>.from(b as Map)))
    .toList();

class ImportedQuestion {
  ImportedQuestion({
    required this.id,
    required this.number,
    required this.page,
    required this.blocks,
    required this.choices,
    this.correctChoiceId,
    this.answerSource = 'none',
    this.warnings = const [],
  });
  final String id;
  final String answerSource;
  final int number, page;
  final List<ExamBlock> blocks;
  final List<ImportedChoice> choices;
  final List<String> warnings;
  final String? correctChoiceId;
  factory ImportedQuestion.fromJson(Map<String, dynamic> json) =>
      ImportedQuestion(
        id: json['id'] as String,
        number: json['number'] as int,
        page: json['page'] as int,
        blocks: _blocks(json['blocks']),
        choices: (json['choices'] as List)
            .map(
              (c) =>
                  ImportedChoice.fromJson(Map<String, dynamic>.from(c as Map)),
            )
            .toList(),
        correctChoiceId: json['correct_choice_id'] as String?,
        answerSource: json['answer_source'] as String? ?? 'none',
        warnings: List<String>.from(json['warnings'] as List? ?? []),
      );
  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'page': page,
    'blocks': blocks.map((b) => b.toJson()).toList(),
    'choices': choices.map((c) => c.toJson()).toList(),
    'correct_choice_id': correctChoiceId,
    'answer_source': answerSource,
    'warnings': warnings,
  };
}

class ImportedExam {
  ImportedExam({
    required this.title,
    required this.sourceName,
    required this.questions,
    this.warnings = const [],
    this.engine = 'datalab',
  });
  final String title;
  final String sourceName, engine;
  final List<ImportedQuestion> questions;
  final List<String> warnings;

  bool get hasFigures => questions.any(
    (question) =>
        question.blocks.any((block) => block.type == 'image') ||
        question.choices.any(
          (choice) => choice.blocks.any((block) => block.type == 'image'),
        ),
  );
  factory ImportedExam.fromJson(Map<String, dynamic> json) => ImportedExam(
    title: json['title'] as String,
    sourceName: json['source_name'] as String,
    engine: json['engine'] as String? ?? 'datalab',
    questions: (json['questions'] as List)
        .map(
          (q) => ImportedQuestion.fromJson(Map<String, dynamic>.from(q as Map)),
        )
        .toList(),
    warnings: List<String>.from(json['warnings'] as List? ?? []),
  );
  Map<String, dynamic> toJson() => {
    'schema_version': 1,
    'title': title,
    'source_name': sourceName,
    'engine': engine,
    'questions': questions.map((q) => q.toJson()).toList(),
    'warnings': warnings,
  };
}
