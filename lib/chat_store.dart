import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'openai_chat_service.dart';

class ChatSession {
  const ChatSession({
    required this.id,
    required this.title,
    required this.settings,
    required this.summary,
    required this.messages,
    required this.logs,
    required this.nextMessageId,
    required this.nextLogId,
  });

  final String id;
  final String title;
  final ChatRequestSettings settings;
  final String summary;
  final List<ChatMessageRecord> messages;
  final List<ChatLogRecord> logs;
  final int nextMessageId;
  final int nextLogId;

  ChatSession copyWith({
    String? id,
    String? title,
    ChatRequestSettings? settings,
    String? summary,
    List<ChatMessageRecord>? messages,
    List<ChatLogRecord>? logs,
    int? nextMessageId,
    int? nextLogId,
  }) {
    return ChatSession(
      id: id ?? this.id,
      title: title ?? this.title,
      settings: settings ?? this.settings,
      summary: summary ?? this.summary,
      messages: messages ?? this.messages,
      logs: logs ?? this.logs,
      nextMessageId: nextMessageId ?? this.nextMessageId,
      nextLogId: nextLogId ?? this.nextLogId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'settings': settings.toJson(),
      'summary': summary,
      'messages': messages.map((message) => message.toJson()).toList(),
      'logs': logs.map((log) => log.toJson()).toList(),
      'nextMessageId': nextMessageId,
      'nextLogId': nextLogId,
    };
  }

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    return ChatSession(
      id: json['id'] as String,
      title: json['title'] as String,
      settings: ChatRequestSettings.fromJson(
        json['settings'] as Map<String, dynamic>,
      ),
      summary: json['summary'] as String? ?? '',
      messages:
          ((json['messages'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>())
              .map(ChatMessageRecord.fromJson)
              .toList(),
      logs:
          ((json['logs'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>())
              .map(ChatLogRecord.fromJson)
              .toList(),
      nextMessageId: json['nextMessageId'] as int? ?? 1,
      nextLogId: json['nextLogId'] as int? ?? 1,
    );
  }
}

class ChatMessageRecord {
  const ChatMessageRecord({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.stats,
  });

  final int id;
  final String role;
  final String text;
  final DateTime createdAt;
  final ChatResponseStats? stats;

  ChatMessageRecord copyWith({
    int? id,
    String? role,
    String? text,
    DateTime? createdAt,
    ChatResponseStats? stats,
  }) {
    return ChatMessageRecord(
      id: id ?? this.id,
      role: role ?? this.role,
      text: text ?? this.text,
      createdAt: createdAt ?? this.createdAt,
      stats: stats ?? this.stats,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'role': role,
      'text': text,
      'createdAt': createdAt.toIso8601String(),
      'stats': stats?.toJson(),
    };
  }

  factory ChatMessageRecord.fromJson(Map<String, dynamic> json) {
    return ChatMessageRecord(
      id: json['id'] as int,
      role: json['role'] as String,
      text: json['text'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      stats: json['stats'] == null
          ? null
          : ChatResponseStats.fromJson(json['stats'] as Map<String, dynamic>),
    );
  }
}

class ChatLogRecord {
  const ChatLogRecord({
    required this.id,
    required this.createdAt,
    required this.prompt,
    required this.settings,
    required this.response,
    this.stats,
    this.error,
  });

  final int id;
  final DateTime createdAt;
  final String prompt;
  final ChatRequestSettings settings;
  final String response;
  final ChatResponseStats? stats;
  final String? error;

  bool get isError => error != null;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'createdAt': createdAt.toIso8601String(),
      'prompt': prompt,
      'settings': settings.toJson(),
      'response': response,
      'stats': stats?.toJson(),
      'error': error,
    };
  }

  factory ChatLogRecord.fromJson(Map<String, dynamic> json) {
    return ChatLogRecord(
      id: json['id'] as int,
      createdAt: DateTime.parse(json['createdAt'] as String),
      prompt: json['prompt'] as String,
      settings: ChatRequestSettings.fromJson(
        json['settings'] as Map<String, dynamic>,
      ),
      response: json['response'] as String,
      stats: json['stats'] == null
          ? null
          : ChatResponseStats.fromJson(json['stats'] as Map<String, dynamic>),
      error: json['error'] as String?,
    );
  }
}

class ChatStoreSnapshot {
  const ChatStoreSnapshot({
    required this.selectedChatId,
    required this.chats,
    required this.nextChatNumber,
  });

  final String? selectedChatId;
  final List<ChatSession> chats;
  final int nextChatNumber;

  Map<String, dynamic> toJson() {
    return {
      'selectedChatId': selectedChatId,
      'nextChatNumber': nextChatNumber,
      'chats': chats.map((chat) => chat.toJson()).toList(),
    };
  }

  factory ChatStoreSnapshot.fromJson(Map<String, dynamic> json) {
    return ChatStoreSnapshot(
      selectedChatId: json['selectedChatId'] as String?,
      nextChatNumber: json['nextChatNumber'] as int? ?? 1,
      chats:
          ((json['chats'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>())
              .map(ChatSession.fromJson)
              .toList(),
    );
  }
}

class ChatStore {
  static const _fileName = 'chats_state.json';

  Future<ChatStoreSnapshot?> load() async {
    final file = await _resolveFile();
    if (!await file.exists()) {
      return null;
    }

    final content = await file.readAsString();
    if (content.trim().isEmpty) {
      return null;
    }

    final decoded = jsonDecode(content) as Map<String, dynamic>;
    return ChatStoreSnapshot.fromJson(decoded);
  }

  Future<void> save(ChatStoreSnapshot snapshot) async {
    final file = await _resolveFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(snapshot.toJson()),
    );
  }

  Future<File> _resolveFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/$_fileName');
  }
}
