/// Карточка теории.
class SummaryCard {
  final String topic;
  final String explanation;
  final String takeaway;

  const SummaryCard({
    required this.topic,
    required this.explanation,
    required this.takeaway,
  });

  factory SummaryCard.fromJson(Map<String, dynamic> json) => SummaryCard(
        topic: (json['topic'] ?? '').toString(),
        explanation: (json['explanation'] ?? '').toString(),
        takeaway: (json['takeaway'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() =>
      {'topic': topic, 'explanation': explanation, 'takeaway': takeaway};
}

/// Вопрос теста.
class QuizQuestion {
  final String question;
  final List<String> options;
  final int correctIndex;
  final String explanation;

  const QuizQuestion({
    required this.question,
    required this.options,
    required this.correctIndex,
    required this.explanation,
  });

  factory QuizQuestion.fromJson(Map<String, dynamic> json) {
    final rawOptions = (json['options'] as List?) ?? const [];
    final options = rawOptions.map((e) => e.toString()).toList();
    var correct = (json['correct_index'] as num?)?.toInt() ?? 0;
    if (options.isEmpty) correct = 0;
    if (correct < 0 || correct >= options.length) correct = 0;
    return QuizQuestion(
      question: (json['question'] ?? '').toString(),
      options: options,
      correctIndex: correct,
      explanation: (json['explanation'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'question': question,
        'options': options,
        'correct_index': correctIndex,
        'explanation': explanation,
      };
}

/// Полный результат разбора лекции.
class LectureResult {
  final String title;
  final List<SummaryCard> cards;
  final List<QuizQuestion> quiz;

  /// Источники из groundingMetadata (Google Search) — «название — url».
  final List<String> sources;

  /// Какой провайдер ИИ (id) и модель подготовили разбор.
  final String? providerUsed;
  final String? modelUsed;

  const LectureResult({
    required this.title,
    required this.cards,
    required this.quiz,
    this.sources = const [],
    this.providerUsed,
    this.modelUsed,
  });

  LectureResult withProvider(String? provider, String? model) => LectureResult(
        title: title,
        cards: cards,
        quiz: quiz,
        sources: sources,
        providerUsed: provider ?? providerUsed,
        modelUsed: model ?? modelUsed,
      );

  factory LectureResult.fromJson(Map<String, dynamic> json) {
    final cards = ((json['summary_cards'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SummaryCard.fromJson)
        .toList();
    final quiz = ((json['quiz'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(QuizQuestion.fromJson)
        .toList();
    return LectureResult(
      title: (json['title'] ?? 'Лекция').toString(),
      cards: cards,
      quiz: quiz,
      sources: ((json['sources'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      providerUsed: json['provider_used']?.toString(),
      modelUsed: json['model_used']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'summary_cards': cards.map((c) => c.toJson()).toList(),
        'quiz': quiz.map((q) => q.toJson()).toList(),
        'sources': sources,
        if (providerUsed != null) 'provider_used': providerUsed,
        if (modelUsed != null) 'model_used': modelUsed,
      };
}

/// Папка-предмет для группировки лекций.
class Folder {
  final String id;
  String name;
  int color; // значение Color в ARGB
  final DateTime createdAt;

  Folder({
    required this.id,
    required this.name,
    required this.color,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'created_at': createdAt.toIso8601String(),
      };

  factory Folder.fromJson(Map<String, dynamic> json) {
    return Folder(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Папка').toString(),
      color: (json['color'] as num?)?.toInt() ?? 0xFF6C5CE7,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

/// Сохранённая в истории лекция.
class SavedLecture {
  final String id;
  String title;
  String? folderId; // null = «Без папки»
  final DateTime createdAt;
  final LectureResult result;
  int? lastScorePercent;

  SavedLecture({
    required this.id,
    required this.title,
    this.folderId,
    required this.createdAt,
    required this.result,
    this.lastScorePercent,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'folder_id': folderId,
        'created_at': createdAt.toIso8601String(),
        'result': result.toJson(),
        'last_score_percent': lastScorePercent,
      };

  factory SavedLecture.fromJson(Map<String, dynamic> json) {
    return SavedLecture(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Лекция').toString(),
      folderId: (json['folder_id'] as String?)?.isEmpty == true
          ? null
          : (json['folder_id'] as String?),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      result: LectureResult.fromJson(
          (json['result'] as Map<String, dynamic>?) ?? const {}),
      lastScorePercent: (json['last_score_percent'] as num?)?.toInt(),
    );
  }
}
