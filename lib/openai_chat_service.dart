import 'dart:convert';
import 'dart:io';

class ChatRequestSettings {
  const ChatRequestSettings({
    required this.model,
    required this.temperature,
    required this.maxTokens,
    required this.systemPrompt,
  });

  final String model;
  final double temperature;
  final int maxTokens;
  final String systemPrompt;

  ChatRequestSettings copyWith({
    String? model,
    double? temperature,
    int? maxTokens,
    String? systemPrompt,
  }) {
    return ChatRequestSettings(
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
      maxTokens: maxTokens ?? this.maxTokens,
      systemPrompt: systemPrompt ?? this.systemPrompt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'model': model,
      'temperature': temperature,
      'maxTokens': maxTokens,
      'systemPrompt': systemPrompt,
    };
  }

  factory ChatRequestSettings.fromJson(Map<String, dynamic> json) {
    return ChatRequestSettings(
      model: json['model'] as String,
      temperature: (json['temperature'] as num).toDouble(),
      maxTokens: json['maxTokens'] as int,
      systemPrompt: json['systemPrompt'] as String? ?? '',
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

  final HttpClient _httpClient;
  Future<ChatResponse> sendPrompt(
    String prompt, {
    required ChatRequestSettings settings,
    List<ChatCompletionMessage> history = const [],
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception(
        'Не найден OPENAI_API_KEY. Добавьте его в .vscode/launch.json через --dart-define.',
      );
    }

    final stopwatch = Stopwatch()..start();

    final request = await _httpClient.postUrl(
      Uri.parse('https://api.openai.com/v1/chat/completions'),
    );

    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_apiKey');
    final transcript = _buildTranscript(
      history: history,
      prompt: prompt,
      systemPrompt: settings.systemPrompt,
    );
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

  static ChatRequestSettings defaultSettings() {
    return ChatRequestSettings(
      model: supportedModels.contains(_model) ? _model : supportedModels.first,
      temperature: supportsCustomTemperature(_model)
          ? 0.7
          : _defaultTemperature,
      maxTokens: 1000,
      systemPrompt: '',
    );
  }

  static bool supportsCustomTemperature(String model) {
    return !fixedTemperatureModels.contains(model);
  }

  static double normalizedTemperatureForModel(String model, double value) {
    return supportsCustomTemperature(model) ? value : _defaultTemperature;
  }

  static String _buildTranscript({
    required List<ChatCompletionMessage> history,
    required String prompt,
    required String systemPrompt,
  }) {
    final buffer = StringBuffer();
    final trimmedSystemPrompt = systemPrompt.trim();

    if (trimmedSystemPrompt.isNotEmpty) {
      buffer
        ..writeln(
          'Это основной промт правила которого нужно учитывать всегда при формирование ответа:',
        )
        ..writeln(trimmedSystemPrompt)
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

    buffer
      ..writeln('Запрос')
      ..writeln('пользователь написал')
      ..writeln(prompt.trim());

    return buffer.toString().trim();
  }
}
