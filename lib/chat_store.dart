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
    required this.facts,
    required this.checkpoints,
    required this.tasks,
    required this.messages,
    required this.logs,
    required this.nextMessageId,
    required this.nextLogId,
    required this.nextTaskId,
    this.activeTaskId,
    this.parentChatId,
    this.parentCheckpointTitle,
  });

  final String id;
  final String title;
  final ChatRequestSettings settings;
  final String summary;
  final Map<String, String> facts;
  final List<ChatCheckpoint> checkpoints;
  final List<ChatTaskRecord> tasks;
  final List<ChatMessageRecord> messages;
  final List<ChatLogRecord> logs;
  final int nextMessageId;
  final int nextLogId;
  final int nextTaskId;
  final int? activeTaskId;
  final String? parentChatId;
  final String? parentCheckpointTitle;

  ChatSession copyWith({
    String? id,
    String? title,
    ChatRequestSettings? settings,
    String? summary,
    Map<String, String>? facts,
    List<ChatCheckpoint>? checkpoints,
    List<ChatTaskRecord>? tasks,
    List<ChatMessageRecord>? messages,
    List<ChatLogRecord>? logs,
    int? nextMessageId,
    int? nextLogId,
    int? nextTaskId,
    int? activeTaskId,
    String? parentChatId,
    String? parentCheckpointTitle,
  }) {
    return ChatSession(
      id: id ?? this.id,
      title: title ?? this.title,
      settings: settings ?? this.settings,
      summary: summary ?? this.summary,
      facts: facts ?? this.facts,
      checkpoints: checkpoints ?? this.checkpoints,
      tasks: tasks ?? this.tasks,
      messages: messages ?? this.messages,
      logs: logs ?? this.logs,
      nextMessageId: nextMessageId ?? this.nextMessageId,
      nextLogId: nextLogId ?? this.nextLogId,
      nextTaskId: nextTaskId ?? this.nextTaskId,
      activeTaskId: activeTaskId ?? this.activeTaskId,
      parentChatId: parentChatId ?? this.parentChatId,
      parentCheckpointTitle:
          parentCheckpointTitle ?? this.parentCheckpointTitle,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'settings': settings.toJson(),
      'summary': summary,
      'facts': facts,
      'checkpoints': checkpoints
          .map((checkpoint) => checkpoint.toJson())
          .toList(),
      'tasks': tasks.map((task) => task.toJson()).toList(),
      'messages': messages.map((message) => message.toJson()).toList(),
      'logs': logs.map((log) => log.toJson()).toList(),
      'nextMessageId': nextMessageId,
      'nextLogId': nextLogId,
      'nextTaskId': nextTaskId,
      'activeTaskId': activeTaskId,
      'parentChatId': parentChatId,
      'parentCheckpointTitle': parentCheckpointTitle,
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
      facts: ((json['facts'] as Map<String, dynamic>?) ?? const {}).map(
        (key, value) => MapEntry(key, value.toString()),
      ),
      checkpoints:
          ((json['checkpoints'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>())
              .map(ChatCheckpoint.fromJson)
              .toList(),
      tasks:
          ((json['tasks'] as List<dynamic>? ?? const [])
                  .cast<Map<String, dynamic>>())
              .map(ChatTaskRecord.fromJson)
              .toList(),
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
      nextTaskId: json['nextTaskId'] as int? ?? 1,
      activeTaskId: json['activeTaskId'] as int?,
      parentChatId: json['parentChatId'] as String?,
      parentCheckpointTitle: json['parentCheckpointTitle'] as String?,
    );
  }
}

class ChatTaskRecord {
  const ChatTaskRecord({
    required this.id,
    required this.text,
    required this.createdAt,
    required this.isCompleted,
    this.completedAt,
  });

  final int id;
  final String text;
  final DateTime createdAt;
  final bool isCompleted;
  final DateTime? completedAt;

  ChatTaskRecord copyWith({
    int? id,
    String? text,
    DateTime? createdAt,
    bool? isCompleted,
    DateTime? completedAt,
  }) {
    return ChatTaskRecord(
      id: id ?? this.id,
      text: text ?? this.text,
      createdAt: createdAt ?? this.createdAt,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'createdAt': createdAt.toIso8601String(),
      'isCompleted': isCompleted,
      'completedAt': completedAt?.toIso8601String(),
    };
  }

  factory ChatTaskRecord.fromJson(Map<String, dynamic> json) {
    return ChatTaskRecord(
      id: json['id'] as int,
      text: json['text'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      isCompleted: json['isCompleted'] as bool? ?? false,
      completedAt: json['completedAt'] == null
          ? null
          : DateTime.parse(json['completedAt'] as String),
    );
  }
}

class ChatCheckpoint {
  const ChatCheckpoint({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.summary,
    required this.facts,
    required this.messages,
    required this.logs,
    required this.nextMessageId,
    required this.nextLogId,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final String summary;
  final Map<String, String> facts;
  final List<ChatMessageRecord> messages;
  final List<ChatLogRecord> logs;
  final int nextMessageId;
  final int nextLogId;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'createdAt': createdAt.toIso8601String(),
      'summary': summary,
      'facts': facts,
      'messages': messages.map((message) => message.toJson()).toList(),
      'logs': logs.map((log) => log.toJson()).toList(),
      'nextMessageId': nextMessageId,
      'nextLogId': nextLogId,
    };
  }

  factory ChatCheckpoint.fromJson(Map<String, dynamic> json) {
    return ChatCheckpoint(
      id: json['id'] as String,
      title: json['title'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      summary: json['summary'] as String? ?? '',
      facts: ((json['facts'] as Map<String, dynamic>?) ?? const {}).map(
        (key, value) => MapEntry(key, value.toString()),
      ),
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
