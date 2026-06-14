import 'dart:convert';
import 'dart:io';

class DialogContextStrategy {
  static const fullHistory = 'full_history';
  static const slidingWindow = 'sliding_window';
  static const stickyFacts = 'sticky_facts';
  static const branching = 'branching';

  static const values = <String>[
    fullHistory,
    slidingWindow,
    stickyFacts,
    branching,
  ];

  static String label(String value) {
    switch (value) {
      case slidingWindow:
        return 'Sliding Window';
      case stickyFacts:
        return 'Sticky Facts / Key-Value Memory';
      case branching:
        return 'Branching';
      case fullHistory:
      default:
        return 'Полная история';
    }
  }
}

class ChatRequestSettings {
  const ChatRequestSettings({
    required this.model,
    required this.temperature,
    required this.maxTokens,
    required this.systemPrompt,
    required this.enforceContextWindowLimit,
    required this.contextStrategy,
    required this.recentMessagesLimit,
    required this.enableContextCompression,
    required this.uncompressedMessagesCount,
    this.contextWindowLimit,
  });

  final String model;
  final double temperature;
  final int maxTokens;
  final String systemPrompt;
  final bool enforceContextWindowLimit;
  final String contextStrategy;
  final int recentMessagesLimit;
  final bool enableContextCompression;
  final int uncompressedMessagesCount;
  final int? contextWindowLimit;

  ChatRequestSettings copyWith({
    String? model,
    double? temperature,
    int? maxTokens,
    String? systemPrompt,
    bool? enforceContextWindowLimit,
    String? contextStrategy,
    int? recentMessagesLimit,
    bool? enableContextCompression,
    int? uncompressedMessagesCount,
    int? contextWindowLimit,
  }) {
    return ChatRequestSettings(
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
      maxTokens: maxTokens ?? this.maxTokens,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      enforceContextWindowLimit:
          enforceContextWindowLimit ?? this.enforceContextWindowLimit,
      contextStrategy: contextStrategy ?? this.contextStrategy,
      recentMessagesLimit: recentMessagesLimit ?? this.recentMessagesLimit,
      enableContextCompression:
          enableContextCompression ?? this.enableContextCompression,
      uncompressedMessagesCount:
          uncompressedMessagesCount ?? this.uncompressedMessagesCount,
      contextWindowLimit: contextWindowLimit ?? this.contextWindowLimit,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'model': model,
      'temperature': temperature,
      'maxTokens': maxTokens,
      'systemPrompt': systemPrompt,
      'enforceContextWindowLimit': enforceContextWindowLimit,
      'contextStrategy': contextStrategy,
      'recentMessagesLimit': recentMessagesLimit,
      'enableContextCompression': enableContextCompression,
      'uncompressedMessagesCount': uncompressedMessagesCount,
      'contextWindowLimit': contextWindowLimit,
    };
  }

  factory ChatRequestSettings.fromJson(Map<String, dynamic> json) {
    return ChatRequestSettings(
      model: json['model'] as String,
      temperature: (json['temperature'] as num).toDouble(),
      maxTokens: json['maxTokens'] as int,
      systemPrompt: json['systemPrompt'] as String? ?? '',
      enforceContextWindowLimit:
          json['enforceContextWindowLimit'] as bool? ?? false,
      contextStrategy:
          json['contextStrategy'] as String? ??
          DialogContextStrategy.fullHistory,
      recentMessagesLimit: json['recentMessagesLimit'] as int? ?? 12,
      enableContextCompression:
          json['enableContextCompression'] as bool? ?? false,
      uncompressedMessagesCount: json['uncompressedMessagesCount'] as int? ?? 4,
      contextWindowLimit: json['contextWindowLimit'] as int?,
    );
  }
}

class ChatResponseStats {
  const ChatResponseStats({
    required this.elapsed,
    this.promptTokens,
    this.completionTokens,
    this.totalTokens,
  });

  final Duration elapsed;
  final int? promptTokens;
  final int? completionTokens;
  final int? totalTokens;

  Map<String, dynamic> toJson() {
    return {
      'elapsedMs': elapsed.inMilliseconds,
      'promptTokens': promptTokens,
      'completionTokens': completionTokens,
      'totalTokens': totalTokens,
    };
  }

  factory ChatResponseStats.fromJson(Map<String, dynamic> json) {
    return ChatResponseStats(
      elapsed: Duration(milliseconds: json['elapsedMs'] as int? ?? 0),
      promptTokens: json['promptTokens'] as int?,
      completionTokens: json['completionTokens'] as int?,
      totalTokens: json['totalTokens'] as int?,
    );
  }
}

class ChatCompletionMessage {
  const ChatCompletionMessage({required this.role, required this.content});

  final String role;
  final String content;

  Map<String, dynamic> toJson() {
    return {'role': role, 'content': content};
  }
}

class ChatResponse {
  const ChatResponse({required this.text, required this.stats});

  final String text;
  final ChatResponseStats stats;
}

class ContextCompressionResult {
  const ContextCompressionResult({
    required this.summary,
    required this.stats,
    required this.compressedMessagesCount,
  });

  final String summary;
  final ChatResponseStats stats;
  final int compressedMessagesCount;
}

class OpenAiChatService {
  OpenAiChatService({HttpClient? httpClient})
    : _httpClient = httpClient ?? HttpClient();

  static const _apiKey = String.fromEnvironment('OPENAI_API_KEY');
  static const _model = String.fromEnvironment(
    'OPENAI_MODEL',
    defaultValue: 'gpt-4.1-mini',
  );
  static const _defaultMaxCompletionTokens = 1000;
  static const _defaultTemperature = 1.0;
  static const supportedModels = <String>[
    'gpt-5.5',
    'gpt-5.4-mini',
    'gpt-5.4-nano',
    'gpt-4.1-mini',
    'gpt-4.1',
    'gpt-4o-mini',
    'gpt-4o',
    'gpt-5.1',
    'gpt-5',
  ];
  static const fixedTemperatureModels = <String>{
    'gpt-5.5',
    'gpt-5.4-mini',
    'gpt-5.4-nano',
  };
  static const modelContextWindows = <String, int>{
    'gpt-5.5': 1000000,
    'gpt-5.4-mini': 400000,
    'gpt-5.4-nano': 400000,
    'gpt-4.1-mini': 1000000,
    'gpt-4.1': 1000000,
    'gpt-4o-mini': 128000,
    'gpt-4o': 128000,
    'gpt-5.1': 1000000,
    'gpt-5': 1000000,
  };

  final HttpClient _httpClient;
  Future<ChatResponse> sendPrompt(
    String prompt, {
    required ChatRequestSettings settings,
    List<ChatCompletionMessage> history = const [],
    String compressedSummary = '',
    Map<String, String> facts = const {},
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception(
        'Не найден OPENAI_API_KEY. Добавьте его в .vscode/launch.json через --dart-define.',
      );
    }

    final stopwatch = Stopwatch()..start();
    final effectivePrompt = settings.enforceContextWindowLimit
        ? _truncatePromptAndHistoryToFit(
            history: history,
            prompt: prompt,
            settings: settings,
            compressedSummary: compressedSummary,
            facts: facts,
          )
        : _PromptWithHistory(
            prompt: prompt,
            history: history,
            compressedSummary: compressedSummary,
          );
    final transcript = _buildTranscript(
      history: effectivePrompt.history,
      prompt: effectivePrompt.prompt,
      systemPrompt: settings.systemPrompt,
      compressedSummary: effectivePrompt.compressedSummary,
      facts: facts,
    );
    return _sendTranscript(
      transcript: transcript,
      settings: settings,
      stopwatch: stopwatch,
    );
  }

  Future<ContextCompressionResult> compressContext({
    required ChatRequestSettings settings,
    required List<ChatCompletionMessage> messagesToCompress,
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception(
        'Не найден OPENAI_API_KEY. Добавьте его в .vscode/launch.json через --dart-define.',
      );
    }

    if (messagesToCompress.isEmpty) {
      throw Exception('Нет сообщений для сжатия.');
    }

    final stopwatch = Stopwatch()..start();
    final sourceTranscript = _buildTranscript(
      history: messagesToCompress,
      prompt: '',
      systemPrompt: '',
      includeLatestPrompt: false,
    );
    final transcript = [
      'Сделай один итоговый markdown-summary по истории диалога ниже.',
      'Сохрани: факты, договоренности, требования, ограничения, принятые решения, важные данные, открытые вопросы и следующий полезный контекст для продолжения.',
      'Не добавляй вымышленные детали.',
      'Пиши кратко, структурно и так, чтобы этот summary можно было потом отправлять модели вместо полной истории.',
      '',
      sourceTranscript,
    ].join('\n');
    final response = await _sendTranscript(
      transcript: transcript,
      settings: settings,
      stopwatch: stopwatch,
    );

    return ContextCompressionResult(
      summary: response.text,
      stats: response.stats,
      compressedMessagesCount: messagesToCompress.length,
    );
  }

  Future<Map<String, String>> updateFacts({
    required ChatRequestSettings settings,
    required Map<String, String> currentFacts,
    required String userMessage,
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception(
        'Не найден OPENAI_API_KEY. Добавьте его в .vscode/launch.json через --dart-define.',
      );
    }

    final stopwatch = Stopwatch()..start();
    final currentFactsJson = const JsonEncoder.withIndent(
      '  ',
    ).convert(currentFacts);
    final transcript = [
      'Обнови память диалога в формате JSON object (ключ-значение).',
      'Сохраняй только важные устойчивые факты: цель, ограничения, предпочтения, решения, договоренности, важные данные.',
      'Если факт устарел, обнови его. Если неважен, не добавляй.',
      'Верни только JSON object без пояснений и markdown.',
      '',
      'Текущие facts:',
      currentFactsJson,
      '',
      'Новое сообщение пользователя:',
      userMessage.trim(),
    ].join('\n');

    final response = await _sendTranscript(
      transcript: transcript,
      settings: settings.copyWith(enableContextCompression: false),
      stopwatch: stopwatch,
    );

    final decoded = jsonDecode(_extractJsonObject(response.text));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Не удалось распознать facts в формате JSON object.');
    }

    final facts = <String, String>{};
    decoded.forEach((key, value) {
      final normalizedKey = key.trim();
      final normalizedValue = value?.toString().trim() ?? '';
      if (normalizedKey.isEmpty || normalizedValue.isEmpty) {
        return;
      }
      facts[normalizedKey] = normalizedValue;
    });
    return facts;
  }

  static ChatRequestSettings defaultSettings() {
    return ChatRequestSettings(
      model: supportedModels.contains(_model) ? _model : supportedModels.first,
      temperature: supportsCustomTemperature(_model)
          ? 0.7
          : _defaultTemperature,
      maxTokens: 1000,
      systemPrompt: '',
      enforceContextWindowLimit: false,
      contextStrategy: DialogContextStrategy.fullHistory,
      recentMessagesLimit: 12,
      enableContextCompression: false,
      uncompressedMessagesCount: 4,
    );
  }

  static bool supportsCustomTemperature(String model) {
    return !fixedTemperatureModels.contains(model);
  }

  static double normalizedTemperatureForModel(String model, double value) {
    return supportsCustomTemperature(model) ? value : _defaultTemperature;
  }

  static int contextWindowForModel(String model) {
    return modelContextWindows[model] ?? 128000;
  }

  static _PromptWithHistory _truncatePromptAndHistoryToFit({
    required List<ChatCompletionMessage> history,
    required String prompt,
    required ChatRequestSettings settings,
    required String compressedSummary,
    required Map<String, String> facts,
  }) {
    final effectiveContextLimit = settings.contextWindowLimit == null
        ? contextWindowForModel(settings.model)
        : settings.contextWindowLimit!.clamp(
            1,
            contextWindowForModel(settings.model),
          );
    final availableInputTokens = (effectiveContextLimit - settings.maxTokens)
        .clamp(1, effectiveContextLimit);

    final trimmedPrompt = _trimLatestPromptToFit(
      prompt: prompt,
      systemPrompt: settings.systemPrompt,
      compressedSummary: compressedSummary,
      facts: facts,
      availableInputTokens: availableInputTokens,
    );

    final selectedHistory = <ChatCompletionMessage>[];
    for (final message in history.reversed) {
      final candidate = [message, ...selectedHistory];
      final transcript = _buildTranscript(
        history: candidate,
        prompt: trimmedPrompt,
        systemPrompt: settings.systemPrompt,
        compressedSummary: compressedSummary,
        facts: facts,
      );
      if (_estimateTokens(transcript) > availableInputTokens) {
        continue;
      }
      selectedHistory.insert(0, message);
    }

    return _PromptWithHistory(
      prompt: trimmedPrompt,
      history: selectedHistory,
      compressedSummary: compressedSummary,
    );
  }

  static String _trimLatestPromptToFit({
    required String prompt,
    required String systemPrompt,
    required String compressedSummary,
    required Map<String, String> facts,
    required int availableInputTokens,
  }) {
    final cleanPrompt = prompt.trim();
    final baseTranscript = _buildTranscript(
      history: const [],
      prompt: cleanPrompt,
      systemPrompt: systemPrompt,
      compressedSummary: compressedSummary,
      facts: facts,
    );
    if (_estimateTokens(baseTranscript) <= availableInputTokens) {
      return cleanPrompt;
    }

    const marker = '[...начало сообщения обрезано по лимиту контекста...]\n';
    var low = 0;
    var high = cleanPrompt.length;
    var best = cleanPrompt;

    while (low <= high) {
      final mid = (low + high) ~/ 2;
      final suffix = cleanPrompt.substring(cleanPrompt.length - mid);
      final candidatePrompt = '$marker$suffix';
      final candidateTranscript = _buildTranscript(
        history: const [],
        prompt: candidatePrompt,
        systemPrompt: systemPrompt,
        compressedSummary: compressedSummary,
        facts: facts,
      );

      if (_estimateTokens(candidateTranscript) <= availableInputTokens) {
        best = candidatePrompt;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    return best;
  }

  static int _estimateTokens(String text) {
    if (text.trim().isEmpty) {
      return 0;
    }

    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return (normalized.runes.length / 4).ceil();
  }

  static String _buildTranscript({
    required List<ChatCompletionMessage> history,
    required String prompt,
    required String systemPrompt,
    String compressedSummary = '',
    Map<String, String> facts = const {},
    bool includeLatestPrompt = true,
  }) {
    final buffer = StringBuffer();
    final trimmedSystemPrompt = systemPrompt.trim();
    final trimmedSummary = compressedSummary.trim();

    if (trimmedSystemPrompt.isNotEmpty) {
      buffer
        ..writeln(
          'Это основной промт правила которого нужно учитывать всегда при формирование ответа:',
        )
        ..writeln(trimmedSystemPrompt)
        ..writeln();
    }

    if (facts.isNotEmpty) {
      buffer.writeln('Важные facts из диалога:');
      for (final entry in facts.entries) {
        buffer.writeln('${entry.key}: ${entry.value}');
      }
      buffer.writeln();
    }

    if (trimmedSummary.isNotEmpty) {
      buffer
        ..writeln('Сжатый контекст предыдущих сообщений:')
        ..writeln(trimmedSummary)
        ..writeln();
    }

    for (final message in history) {
      if (message.role == 'user') {
        buffer
          ..writeln('Запрос')
          ..writeln('пользователь написал')
          ..writeln(message.content.trim())
          ..writeln();
        continue;
      }

      if (message.role == 'assistant') {
        buffer
          ..writeln('Ответ')
          ..writeln('Чат ответил')
          ..writeln(message.content.trim())
          ..writeln();
      }
    }

    if (includeLatestPrompt) {
      buffer
        ..writeln('Запрос')
        ..writeln('пользователь написал')
        ..writeln(prompt.trim());
    }

    return buffer.toString().trim();
  }

  static String _extractJsonObject(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      return trimmed;
    }

    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) {
      throw Exception('Модель не вернула JSON object.');
    }
    return trimmed.substring(start, end + 1);
  }

  Future<ChatResponse> _sendTranscript({
    required String transcript,
    required ChatRequestSettings settings,
    required Stopwatch stopwatch,
  }) async {
    final request = await _httpClient.postUrl(
      Uri.parse('https://api.openai.com/v1/chat/completions'),
    );

    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_apiKey');

    final requestBody = <String, Object>{
      'model': settings.model,
      'max_completion_tokens': settings.maxTokens.clamp(
        1,
        _defaultMaxCompletionTokens * 128,
      ),
      'messages': [
        {'role': 'user', 'content': transcript},
      ],
    };

    if (supportsCustomTemperature(settings.model)) {
      requestBody['temperature'] = settings.temperature;
    }

    request.add(utf8.encode(jsonEncode(requestBody)));

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    stopwatch.stop();
    final decoded = jsonDecode(body) as Map<String, dynamic>;

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error =
          (decoded['error'] as Map<String, dynamic>?)?['message'] as String? ??
          'Неизвестная ошибка OpenAI';
      throw Exception(error);
    }

    final choices = decoded['choices'] as List<dynamic>? ?? const [];
    final firstChoice = choices.isNotEmpty
        ? choices.first as Map<String, dynamic>
        : null;
    final message = firstChoice?['message'] as Map<String, dynamic>?;
    final content = message?['content'] as String?;

    if (content == null || content.trim().isEmpty) {
      throw Exception('OpenAI вернул пустой ответ.');
    }

    final usage = decoded['usage'] as Map<String, dynamic>?;
    final stats = ChatResponseStats(
      elapsed: stopwatch.elapsed,
      promptTokens: usage?['prompt_tokens'] as int?,
      completionTokens: usage?['completion_tokens'] as int?,
      totalTokens: usage?['total_tokens'] as int?,
    );

    return ChatResponse(text: content.trim(), stats: stats);
  }
}

class _PromptWithHistory {
  const _PromptWithHistory({
    required this.prompt,
    required this.history,
    required this.compressedSummary,
  });

  final String prompt;
  final List<ChatCompletionMessage> history;
  final String compressedSummary;
}
