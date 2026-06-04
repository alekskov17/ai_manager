import 'dart:convert';
import 'dart:io';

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

  final HttpClient _httpClient;

  Future<ChatResponse> sendPrompt(String prompt) async {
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
    request.add(
      utf8.encode(
        jsonEncode({
          'model': _model,
          'messages': [
            {'role': 'user', 'content': prompt},
          ],
        }),
      ),
    );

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
