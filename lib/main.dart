import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'chat_store.dart';
import 'openai_chat_service.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.chatStore});

  final ChatStore? chatStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Manager',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),
          brightness: Brightness.light,
        ),
      ),
      home: PromptScreen(chatStore: chatStore),
    );
  }
}

class PromptScreen extends StatefulWidget {
  const PromptScreen({super.key, this.chatStore});

  final ChatStore? chatStore;

  @override
  State<PromptScreen> createState() => _PromptScreenState();
}

class _PromptScreenState extends State<PromptScreen> {
  final _promptController = TextEditingController();
  final _taskController = TextEditingController();
  final _chatService = OpenAiChatService();
  final _scrollController = ScrollController();
  late final ChatStore _chatStore;

  List<ChatSession> _chats = [];
  String? _selectedChatId;
  int _nextChatNumber = 1;
  bool _isInitializing = true;
  bool _isSending = false;
  bool _isCompressingContext = false;

  ChatSession? get _selectedChat {
    if (_selectedChatId == null) {
      return null;
    }

    try {
      return _chats.firstWhere((chat) => chat.id == _selectedChatId);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _chatStore = widget.chatStore ?? ChatStore();
    _loadChats();
  }

  @override
  void dispose() {
    _promptController.dispose();
    _taskController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadChats() async {
    try {
      final snapshot = await _chatStore.load();
      if (!mounted) {
        return;
      }

      if (snapshot == null || snapshot.chats.isEmpty) {
        final chat = _createEmptyChat(id: _generateChatId(1), number: 1);
        setState(() {
          _chats = [chat];
          _selectedChatId = chat.id;
          _nextChatNumber = 2;
          _isInitializing = false;
        });
        await _persistChats();
        return;
      }

      setState(() {
        _chats = snapshot.chats;
        _selectedChatId = snapshot.selectedChatId ?? snapshot.chats.first.id;
        _nextChatNumber = snapshot.nextChatNumber;
        _isInitializing = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      final chat = _createEmptyChat(id: _generateChatId(1), number: 1);
      setState(() {
        _chats = [chat];
        _selectedChatId = chat.id;
        _nextChatNumber = 2;
        _isInitializing = false;
      });
    }
  }

  Future<void> _persistChats() {
    return _chatStore.save(
      ChatStoreSnapshot(
        selectedChatId: _selectedChatId,
        chats: _chats,
        nextChatNumber: _nextChatNumber,
      ),
    );
  }

  ChatSession _createEmptyChat({required String id, required int number}) {
    return ChatSession(
      id: id,
      title: 'Новый чат $number',
      settings: OpenAiChatService.defaultSettings(),
      summary: '',
      facts: const {},
      checkpoints: const [],
      tasks: const [],
      messages: const [],
      logs: const [],
      nextMessageId: 1,
      nextLogId: 1,
      nextTaskId: 1,
      activeTaskId: null,
    );
  }

  String _generateChatId(int number) {
    return 'chat_${DateTime.now().millisecondsSinceEpoch}_$number';
  }

  Future<void> _createNewChat() async {
    final number = _nextChatNumber;
    final chat = _createEmptyChat(id: _generateChatId(number), number: number);

    setState(() {
      _chats = [..._chats, chat];
      _selectedChatId = chat.id;
      _nextChatNumber = number + 1;
    });

    await _persistChats();
  }

  Future<void> _selectChat(String chatId) async {
    setState(() {
      _selectedChatId = chatId;
    });
    await _persistChats();
  }

  Future<void> _updateSelectedChat(ChatSession updatedChat) async {
    setState(() {
      _chats = _chats
          .map((chat) => chat.id == updatedChat.id ? updatedChat : chat)
          .toList();
    });
    await _persistChats();
  }

  ChatSession _renameChatIfNeeded(ChatSession chat, String prompt) {
    final trimmed = prompt.trim();
    if (!chat.title.startsWith('Новый чат') || trimmed.isEmpty) {
      return chat;
    }

    final singleLine = trimmed.replaceAll(RegExp(r'\s+'), ' ');
    final nextTitle = singleLine.length > 40
        ? '${singleLine.substring(0, 40)}...'
        : singleLine;
    return chat.copyWith(title: nextTitle);
  }

  Future<void> _scrollToBottom() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!_scrollController.hasClients) {
      return;
    }

    await _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _openSettings() async {
    final chat = _selectedChat;
    if (chat == null) {
      return;
    }

    final settings = await Navigator.of(context).push<ChatRequestSettings>(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(initialSettings: chat.settings),
      ),
    );

    if (settings == null || !mounted) {
      return;
    }

    await _updateSelectedChat(chat.copyWith(settings: settings));
  }

  Future<void> _openLogs() async {
    final chat = _selectedChat;
    if (chat == null) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LogsScreen(
          chatTitle: chat.title,
          logs: List<ChatLogRecord>.unmodifiable(chat.logs),
        ),
      ),
    );
  }

  List<ChatCompletionMessage> _buildHistory(ChatSession chat) {
    final messages = _messagesForRequest(chat);
    return messages
        .map(
          (message) =>
              ChatCompletionMessage(role: message.role, content: message.text),
        )
        .toList();
  }

  List<ChatMessageRecord> _messagesForRequest(ChatSession chat) {
    if (chat.settings.contextStrategy == DialogContextStrategy.slidingWindow ||
        chat.settings.contextStrategy == DialogContextStrategy.stickyFacts) {
      final keepCount = chat.settings.recentMessagesLimit.clamp(
        0,
        chat.messages.length,
      );
      if (keepCount == 0) {
        return const [];
      }

      return chat.messages.sublist(chat.messages.length - keepCount);
    }

    if (!chat.settings.enableContextCompression ||
        chat.summary.trim().isEmpty) {
      return chat.messages;
    }

    final keepCount = chat.settings.uncompressedMessagesCount.clamp(
      0,
      chat.messages.length,
    );
    if (keepCount == 0) {
      return const [];
    }

    return chat.messages.sublist(chat.messages.length - keepCount);
  }

  Map<String, String> _factsForRequest(ChatSession chat) {
    if (chat.settings.contextStrategy != DialogContextStrategy.stickyFacts) {
      return const {};
    }

    return chat.facts;
  }

  ChatTaskRecord? _nextPendingTask(ChatSession chat) {
    for (final task in chat.tasks) {
      if (!task.isCompleted) {
        return task;
      }
    }
    return null;
  }

  int _taskDisplayIndex(ChatSession chat, ChatTaskRecord task) {
    return chat.tasks.indexWhere((item) => item.id == task.id) + 1;
  }

  Future<void> _addTask() async {
    final chat = _selectedChat;
    final text = _taskController.text.trim();
    if (chat == null || text.isEmpty) {
      return;
    }

    final task = ChatTaskRecord(
      id: chat.nextTaskId,
      text: text,
      createdAt: DateTime.now(),
      isCompleted: false,
    );

    _taskController.clear();
    await _updateSelectedChat(
      chat.copyWith(
        tasks: [...chat.tasks, task],
        nextTaskId: chat.nextTaskId + 1,
      ),
    );
  }

  Future<void> _deleteTask(int taskId) async {
    final chat = _selectedChat;
    if (chat == null) {
      return;
    }

    await _updateSelectedChat(
      chat.copyWith(
        tasks: chat.tasks.where((task) => task.id != taskId).toList(),
        activeTaskId: chat.activeTaskId == taskId ? null : chat.activeTaskId,
      ),
    );
  }

  Future<void> _runNextTask({bool showEmptyMessage = true}) async {
    final chat = _selectedChat;
    if (chat == null || _isSending) {
      return;
    }

    final task = _nextPendingTask(chat);
    if (task == null) {
      if (showEmptyMessage) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Нет невыполненных заданий')),
        );
      }
      return;
    }

    final taskNumber = _taskDisplayIndex(chat, task);
    final prompt = 'Задание #$taskNumber\n${task.text}';
    await _sendPrompt(
      externalPrompt: prompt,
      taskId: task.id,
      rawPromptForLog: task.text,
    );
  }

  List<ChatMessageRecord> _messagesForCompression(ChatSession chat) {
    final keepCount = chat.settings.uncompressedMessagesCount.clamp(
      0,
      chat.messages.length,
    );
    final compressCount = chat.messages.length - keepCount;
    if (compressCount <= 0) {
      return const [];
    }

    return chat.messages.sublist(0, compressCount);
  }

  Future<void> _compressCurrentChatContext() async {
    final chat = _selectedChat;
    if (chat == null || _isSending || _isCompressingContext) {
      return;
    }

    final messagesToCompress = _messagesForCompression(chat);
    if (messagesToCompress.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Недостаточно сообщений для сжатия текущего контекста'),
        ),
      );
      return;
    }

    final history = messagesToCompress
        .map(
          (message) =>
              ChatCompletionMessage(role: message.role, content: message.text),
        )
        .toList();

    FocusScope.of(context).unfocus();
    setState(() {
      _isCompressingContext = true;
    });

    try {
      final result = await _chatService.compressContext(
        settings: chat.settings,
        messagesToCompress: history,
      );
      if (!mounted) {
        return;
      }

      final currentChat = _selectedChat;
      if (currentChat == null || currentChat.id != chat.id) {
        return;
      }

      final log = ChatLogRecord(
        id: currentChat.nextLogId,
        createdAt: DateTime.now(),
        prompt:
            'Сжатие контекста: ${result.compressedMessagesCount} сообщений. Без сжатия оставлено последних ${currentChat.settings.uncompressedMessagesCount} сообщений.',
        settings: currentChat.settings,
        response: result.summary,
        stats: result.stats,
      );

      await _updateSelectedChat(
        currentChat.copyWith(
          summary: result.summary,
          logs: [log, ...currentChat.logs],
          nextLogId: currentChat.nextLogId + 1,
        ),
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Контекст успешно сжат')));
    } catch (error) {
      if (!mounted) {
        return;
      }

      final currentChat = _selectedChat;
      if (currentChat != null && currentChat.id == chat.id) {
        final log = ChatLogRecord(
          id: currentChat.nextLogId,
          createdAt: DateTime.now(),
          prompt: 'Сжатие контекста',
          settings: currentChat.settings,
          response: 'Ошибка: $error',
          error: error.toString(),
        );

        await _updateSelectedChat(
          currentChat.copyWith(
            logs: [log, ...currentChat.logs],
            nextLogId: currentChat.nextLogId + 1,
          ),
        );
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Ошибка сжатия: $error')));
    } finally {
      if (mounted) {
        setState(() {
          _isCompressingContext = false;
        });
      }
    }
  }

  Future<void> _sendPrompt({
    String? externalPrompt,
    int? taskId,
    String? rawPromptForLog,
  }) async {
    final chat = _selectedChat;
    final prompt = (externalPrompt ?? _promptController.text).trim();
    if (chat == null || prompt.isEmpty || _isSending) {
      return;
    }

    final requestSettings = chat.settings;
    final history = _buildHistory(chat);
    final compressedSummary =
        requestSettings.contextStrategy == DialogContextStrategy.fullHistory &&
            requestSettings.enableContextCompression
        ? chat.summary.trim()
        : '';
    final requestFacts = _factsForRequest(chat);
    final userMessage = ChatMessageRecord(
      id: chat.nextMessageId,
      role: 'user',
      text: prompt,
      createdAt: DateTime.now(),
    );

    FocusScope.of(context).unfocus();
    if (externalPrompt == null) {
      _promptController.clear();
    }

    final chatWithPrompt = _renameChatIfNeeded(
      chat.copyWith(
        messages: [...chat.messages, userMessage],
        nextMessageId: chat.nextMessageId + 1,
        activeTaskId: taskId,
      ),
      rawPromptForLog ?? prompt,
    );

    setState(() {
      _isSending = true;
      _chats = _chats
          .map((item) => item.id == chat.id ? chatWithPrompt : item)
          .toList();
    });
    await _persistChats();
    await _scrollToBottom();

    var shouldAutoRunNextTask = false;

    try {
      Map<String, String> updatedFacts = requestFacts;
      if (requestSettings.contextStrategy ==
          DialogContextStrategy.stickyFacts) {
        try {
          updatedFacts = await _chatService.updateFacts(
            settings: requestSettings,
            currentFacts: chat.facts,
            userMessage: rawPromptForLog ?? prompt,
          );
          if (mounted) {
            final selected = _selectedChat;
            if (selected != null && selected.id == chat.id) {
              await _updateSelectedChat(selected.copyWith(facts: updatedFacts));
            }
          }
        } catch (_) {
          updatedFacts = chat.facts;
        }
      }

      final response = await _chatService.sendPrompt(
        prompt,
        settings: requestSettings,
        history: history,
        compressedSummary: compressedSummary,
        facts: updatedFacts,
      );
      if (!mounted) {
        return;
      }

      final currentChat = _selectedChat;
      if (currentChat == null || currentChat.id != chat.id) {
        return;
      }

      final assistantMessage = ChatMessageRecord(
        id: currentChat.nextMessageId,
        role: 'assistant',
        text: response.text,
        createdAt: DateTime.now(),
        stats: response.stats,
      );
      final log = ChatLogRecord(
        id: currentChat.nextLogId,
        createdAt: DateTime.now(),
        prompt: rawPromptForLog ?? prompt,
        settings: requestSettings,
        response: response.text,
        stats: response.stats,
      );

      final updatedTasks = currentChat.tasks
          .map(
            (task) => task.id == taskId
                ? task.copyWith(isCompleted: true, completedAt: DateTime.now())
                : task,
          )
          .toList();
      shouldAutoRunNextTask =
          taskId != null && updatedTasks.any((task) => !task.isCompleted);

      await _updateSelectedChat(
        currentChat.copyWith(
          facts: updatedFacts,
          tasks: updatedTasks,
          messages: [...currentChat.messages, assistantMessage],
          logs: [log, ...currentChat.logs],
          nextMessageId: currentChat.nextMessageId + 1,
          nextLogId: currentChat.nextLogId + 1,
          activeTaskId: null,
        ),
      );
      await _scrollToBottom();
    } catch (error) {
      if (!mounted) {
        return;
      }

      final currentChat = _selectedChat;
      if (currentChat == null || currentChat.id != chat.id) {
        return;
      }

      final errorText = 'Ошибка: $error';
      final assistantMessage = ChatMessageRecord(
        id: currentChat.nextMessageId,
        role: 'assistant',
        text: errorText,
        createdAt: DateTime.now(),
      );
      final log = ChatLogRecord(
        id: currentChat.nextLogId,
        createdAt: DateTime.now(),
        prompt: rawPromptForLog ?? prompt,
        settings: requestSettings,
        response: errorText,
        error: error.toString(),
      );

      await _updateSelectedChat(
        currentChat.copyWith(
          messages: [...currentChat.messages, assistantMessage],
          logs: [log, ...currentChat.logs],
          nextMessageId: currentChat.nextMessageId + 1,
          nextLogId: currentChat.nextLogId + 1,
          activeTaskId: null,
        ),
      );
      await _scrollToBottom();
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
        });
        if (shouldAutoRunNextTask) {
          Future.microtask(() => _runNextTask(showEmptyMessage: false));
        }
      }
    }
  }

  Future<void> _copyMessage(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Сообщение скопировано')));
  }

  Future<void> _deleteMessage(int id) async {
    final chat = _selectedChat;
    if (chat == null) {
      return;
    }

    await _updateSelectedChat(
      chat.copyWith(
        messages: chat.messages.where((message) => message.id != id).toList(),
      ),
    );
  }

  Future<void> _clearCurrentChatHistory() async {
    final chat = _selectedChat;
    if (chat == null) {
      return;
    }

    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Очистить историю?'),
          content: const Text(
            'Будут удалены все сообщения, логи, facts, summary и checkpoints текущего чата. Настройки чата сохранятся.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Очистить'),
            ),
          ],
        );
      },
    );

    if (shouldClear != true) {
      return;
    }

    await _updateSelectedChat(
      chat.copyWith(
        summary: '',
        facts: const {},
        tasks: const [],
        messages: const [],
        logs: const [],
        checkpoints: const [],
        nextMessageId: 1,
        nextLogId: 1,
        nextTaskId: 1,
        activeTaskId: null,
      ),
    );
  }

  Future<void> _deleteChat(String chatId) async {
    ChatSession? chat;
    for (final item in _chats) {
      if (item.id == chatId) {
        chat = item;
        break;
      }
    }
    if (chat == null) {
      return;
    }
    final existingChat = chat;

    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Удалить диалог?'),
          content: Text(
            'Диалог "${existingChat.title}" будет удалён полностью вместе с историей, логами, facts, summary и checkpoints.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Удалить'),
            ),
          ],
        );
      },
    );

    if (shouldDelete != true) {
      return;
    }

    final remainingChats = _chats.where((item) => item.id != chatId).toList();
    if (remainingChats.isEmpty) {
      final number = _nextChatNumber;
      final fallbackChat = _createEmptyChat(
        id: _generateChatId(number),
        number: number,
      );
      setState(() {
        _chats = [fallbackChat];
        _selectedChatId = fallbackChat.id;
        _nextChatNumber = number + 1;
      });
      await _persistChats();
      return;
    }

    setState(() {
      _chats = remainingChats;
      if (_selectedChatId == chatId) {
        _selectedChatId = remainingChats.first.id;
      }
    });
    await _persistChats();
  }

  Future<void> _createCheckpoint() async {
    final chat = _selectedChat;
    if (chat == null) {
      return;
    }

    final controller = TextEditingController(
      text: 'Checkpoint ${chat.checkpoints.length + 1}',
    );
    final title = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Сохранить checkpoint'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Название checkpoint',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text('Сохранить'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (title == null || title.trim().isEmpty) {
      return;
    }

    final checkpoint = ChatCheckpoint(
      id: 'checkpoint_${DateTime.now().millisecondsSinceEpoch}',
      title: title.trim(),
      createdAt: DateTime.now(),
      summary: chat.summary,
      facts: Map<String, String>.from(chat.facts),
      messages: List<ChatMessageRecord>.from(chat.messages),
      logs: List<ChatLogRecord>.from(chat.logs),
      nextMessageId: chat.nextMessageId,
      nextLogId: chat.nextLogId,
    );

    await _updateSelectedChat(
      chat.copyWith(checkpoints: [...chat.checkpoints, checkpoint]),
    );
  }

  Future<void> _createBranchFromCheckpoint() async {
    final chat = _selectedChat;
    if (chat == null || chat.checkpoints.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала создайте хотя бы один checkpoint'),
        ),
      );
      return;
    }

    ChatCheckpoint? selectedCheckpoint = chat.checkpoints.last;
    final branchNameController = TextEditingController(
      text: '${chat.title} / ветка $_nextChatNumber',
    );

    final shouldCreate = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Создать ветку'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedCheckpoint?.id,
                      decoration: const InputDecoration(
                        labelText: 'Checkpoint',
                        border: OutlineInputBorder(),
                      ),
                      items: chat.checkpoints
                          .map(
                            (checkpoint) => DropdownMenuItem<String>(
                              value: checkpoint.id,
                              child: Text(checkpoint.title),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setDialogState(() {
                          selectedCheckpoint = chat.checkpoints.firstWhere(
                            (checkpoint) => checkpoint.id == value,
                          );
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: branchNameController,
                      decoration: const InputDecoration(
                        labelText: 'Название новой ветки',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Отмена'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Создать'),
                ),
              ],
            );
          },
        );
      },
    );

    if (shouldCreate != true || selectedCheckpoint == null) {
      branchNameController.dispose();
      return;
    }

    final checkpoint = selectedCheckpoint!;
    final branchTitle = branchNameController.text.trim().isEmpty
        ? '${chat.title} / ветка $_nextChatNumber'
        : branchNameController.text.trim();
    branchNameController.dispose();

    final branchId = _generateChatId(_nextChatNumber);
    final branchChat = ChatSession(
      id: branchId,
      title: branchTitle,
      settings: chat.settings.copyWith(
        contextStrategy: DialogContextStrategy.branching,
      ),
      summary: checkpoint.summary,
      facts: Map<String, String>.from(checkpoint.facts),
      checkpoints: List<ChatCheckpoint>.from(chat.checkpoints),
      tasks: const [],
      messages: List<ChatMessageRecord>.from(checkpoint.messages),
      logs: List<ChatLogRecord>.from(checkpoint.logs),
      nextMessageId: checkpoint.nextMessageId,
      nextLogId: checkpoint.nextLogId,
      nextTaskId: 1,
      activeTaskId: null,
      parentChatId: chat.id,
      parentCheckpointTitle: checkpoint.title,
    );

    setState(() {
      _chats = [..._chats, branchChat];
      _selectedChatId = branchId;
      _nextChatNumber += 1;
    });
    await _persistChats();
  }

  Widget _buildChatList(ThemeData theme) {
    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(
          right: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: _createNewChat,
              icon: const Icon(Icons.add_comment_outlined),
              label: const Text('Новый чат'),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: _chats.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
              itemBuilder: (context, index) {
                final chat = _chats[index];
                final isSelected = chat.id == _selectedChatId;
                return ListTile(
                  selected: isSelected,
                  leading: Icon(
                    chat.parentChatId == null
                        ? Icons.chat_bubble_outline
                        : Icons.account_tree_outlined,
                  ),
                  title: Text(
                    chat.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    chat.parentCheckpointTitle == null
                        ? 'Сообщений: ${chat.messages.length}'
                        : 'Ветка от: ${chat.parentCheckpointTitle}',
                    maxLines: 1,
                  ),
                  trailing: IconButton(
                    onPressed: () => _deleteChat(chat.id),
                    tooltip: 'Удалить диалог',
                    icon: const Icon(Icons.delete_outline),
                  ),
                  onTap: () => _selectChat(chat.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConversationArea(ThemeData theme, ChatSession chat) {
    final chatStats = ChatSummaryStats.fromLogs(chat.logs);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(chat.title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            'Model: ${chat.settings.model}  |  Temperature: ${chat.settings.temperature.toStringAsFixed(1)}  |  Max tokens: ${chat.settings.maxTokens}  |  Логов: ${chat.logs.length}',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Text(
            'Стратегия контекста: ${DialogContextStrategy.label(chat.settings.contextStrategy)}',
            style: theme.textTheme.bodySmall,
          ),
          if (chat.settings.contextStrategy ==
                  DialogContextStrategy.slidingWindow ||
              chat.settings.contextStrategy ==
                  DialogContextStrategy.stickyFacts) ...[
            const SizedBox(height: 8),
            Text(
              'Последних сообщений в контексте: ${chat.settings.recentMessagesLimit}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (chat.settings.systemPrompt.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Системный промт: задан', style: theme.textTheme.bodySmall),
          ],
          if (chat.settings.enforceContextWindowLimit) ...[
            const SizedBox(height: 8),
            Text(
              'Ограничение окна контекста: включено (${chat.settings.contextWindowLimit ?? OpenAiChatService.contextWindowForModel(chat.settings.model)} токенов)',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (chat.settings.contextStrategy ==
                  DialogContextStrategy.fullHistory &&
              chat.settings.enableContextCompression) ...[
            const SizedBox(height: 8),
            Text(
              'Сжатие контекста: включено, без сжатия последних ${chat.settings.uncompressedMessagesCount} сообщений',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (chat.facts.isNotEmpty) ...[
            const SizedBox(height: 12),
            FactsCard(facts: chat.facts),
          ],
          if (chatStats.hasData) ...[
            const SizedBox(height: 8),
            ChatSummaryStatsCard(stats: chatStats),
          ],
          if (chat.summary.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            ContextSummaryCard(summary: chat.summary),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: chat.messages.isEmpty
                  ? Center(
                      child: Text(
                        'Сообщения этого чата появятся здесь.',
                        style: theme.textTheme.bodyLarge,
                      ),
                    )
                  : Scrollbar(
                      controller: _scrollController,
                      thumbVisibility: true,
                      child: ListView.separated(
                        controller: _scrollController,
                        itemCount: chat.messages.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final message = chat.messages[index];
                          return ConversationMessageCard(
                            key: ValueKey('${chat.id}_${message.id}'),
                            message: message,
                            onCopy: () => _copyMessage(message.text),
                            onDelete: () => _deleteMessage(message.id),
                          );
                        },
                      ),
                    ),
            ),
          ),
          if (_isSending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Text(
                  'Ждём ответ от ChatGPT...',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          if (chat.settings.contextStrategy ==
                  DialogContextStrategy.fullHistory &&
              chat.settings.enableContextCompression) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _isSending || _isCompressingContext
                    ? null
                    : _compressCurrentChatContext,
                icon: _isCompressingContext
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.compress_outlined),
                label: Text(
                  _isCompressingContext
                      ? 'Сжимаем контекст...'
                      : 'Сжать контекст',
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _promptController,
            minLines: 3,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Введите промт',
              hintText: 'Напишите сообщение для ChatGPT',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _sendPrompt(),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: _isSending || _isCompressingContext
                  ? null
                  : _sendPrompt,
              icon: const Icon(Icons.send),
              label: Text(_isSending ? 'Отправляется...' : 'Отправить'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTasksPanel(ThemeData theme, ChatSession chat) {
    final nextTask = _nextPendingTask(chat);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(
          left: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Задания', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _taskController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Новое задание',
                hintText: 'Добавьте задание в очередь',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _addTask,
              icon: const Icon(Icons.playlist_add_outlined),
              label: const Text('Добавить задание'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _isSending || nextTask == null ? null : _runNextTask,
              icon: const Icon(Icons.play_arrow_outlined),
              label: Text(
                _isSending ? 'Ожидаем ответ...' : 'Запустить следующее',
              ),
            ),
            if (nextTask != null) ...[
              const SizedBox(height: 8),
              Text(
                'Следующее: #${_taskDisplayIndex(chat, nextTask)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            Expanded(
              child: chat.tasks.isEmpty
                  ? Center(
                      child: Text(
                        'Очередь заданий пока пуста.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      itemCount: chat.tasks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final task = chat.tasks[index];
                        final isActive = chat.activeTaskId == task.id;
                        final taskNumber = index + 1;
                        return TaskCard(
                          taskNumber: taskNumber,
                          task: task,
                          isActive: isActive,
                          onDelete: () => _deleteTask(task.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedChat = _selectedChat;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Manager'),
        actions: [
          IconButton(
            onPressed:
                selectedChat != null &&
                    selectedChat.settings.contextStrategy ==
                        DialogContextStrategy.branching
                ? _createCheckpoint
                : null,
            tooltip: 'Checkpoint',
            icon: const Icon(Icons.flag_outlined),
          ),
          IconButton(
            onPressed:
                selectedChat != null &&
                    selectedChat.settings.contextStrategy ==
                        DialogContextStrategy.branching
                ? _createBranchFromCheckpoint
                : null,
            tooltip: 'Создать ветку',
            icon: const Icon(Icons.call_split_outlined),
          ),
          IconButton(
            onPressed: selectedChat == null ? null : _clearCurrentChatHistory,
            tooltip: 'Очистить историю диалога',
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          IconButton(
            onPressed: selectedChat == null
                ? null
                : () => _deleteChat(selectedChat.id),
            tooltip: 'Удалить диалог',
            icon: const Icon(Icons.delete_forever_outlined),
          ),
          IconButton(
            onPressed: selectedChat == null ? null : _openLogs,
            tooltip: 'Логи',
            icon: const Icon(Icons.history_outlined),
          ),
          IconButton(
            onPressed: selectedChat == null ? null : _openSettings,
            tooltip: 'Настройки чата',
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: _isInitializing
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final showTasksOnRight =
                    selectedChat != null && constraints.maxWidth >= 1200;

                return Row(
                  children: [
                    _buildChatList(theme),
                    Expanded(
                      child: selectedChat == null
                          ? const Center(child: Text('Выберите чат'))
                          : showTasksOnRight
                          ? Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: _buildConversationArea(
                                    theme,
                                    selectedChat,
                                  ),
                                ),
                                Expanded(
                                  flex: 1,
                                  child: _buildTasksPanel(theme, selectedChat),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                Expanded(
                                  child: _buildConversationArea(
                                    theme,
                                    selectedChat,
                                  ),
                                ),
                                SizedBox(
                                  height: 300,
                                  child: _buildTasksPanel(theme, selectedChat),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.initialSettings});

  final ChatRequestSettings initialSettings;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String _model;
  late String _contextStrategy;
  late double _temperature;
  late bool _enforceContextWindowLimit;
  late bool _enableContextCompression;
  late final TextEditingController _maxTokensController;
  late final TextEditingController _recentMessagesLimitController;
  late final TextEditingController _contextWindowLimitController;
  late final TextEditingController _uncompressedMessagesCountController;
  late final TextEditingController _systemPromptController;

  @override
  void initState() {
    super.initState();
    _model = widget.initialSettings.model;
    _contextStrategy = widget.initialSettings.contextStrategy;
    _temperature = widget.initialSettings.temperature;
    _enforceContextWindowLimit =
        widget.initialSettings.enforceContextWindowLimit;
    _enableContextCompression = widget.initialSettings.enableContextCompression;
    _maxTokensController = TextEditingController(
      text: widget.initialSettings.maxTokens.toString(),
    );
    _recentMessagesLimitController = TextEditingController(
      text: widget.initialSettings.recentMessagesLimit.toString(),
    );
    _contextWindowLimitController = TextEditingController(
      text: widget.initialSettings.contextWindowLimit?.toString() ?? '',
    );
    _uncompressedMessagesCountController = TextEditingController(
      text: widget.initialSettings.uncompressedMessagesCount.toString(),
    );
    _systemPromptController = TextEditingController(
      text: widget.initialSettings.systemPrompt,
    );
  }

  @override
  void dispose() {
    _maxTokensController.dispose();
    _recentMessagesLimitController.dispose();
    _contextWindowLimitController.dispose();
    _uncompressedMessagesCountController.dispose();
    _systemPromptController.dispose();
    super.dispose();
  }

  void _saveSettings() {
    final maxTokens = int.tryParse(_maxTokensController.text.trim());
    final rawContextLimit = _contextWindowLimitController.text.trim();
    final contextWindowLimit = rawContextLimit.isEmpty
        ? null
        : int.tryParse(rawContextLimit);
    final rawRecentLimit = _recentMessagesLimitController.text.trim();
    final recentMessagesLimit = rawRecentLimit.isEmpty
        ? null
        : int.tryParse(rawRecentLimit);
    final rawUncompressedMessages = _uncompressedMessagesCountController.text
        .trim();
    final uncompressedMessagesCount = rawUncompressedMessages.isEmpty
        ? null
        : int.tryParse(rawUncompressedMessages);
    if (maxTokens == null || maxTokens <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите корректное ограничение токенов')),
      );
      return;
    }
    if (contextWindowLimit != null && contextWindowLimit <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Введите корректный лимит окна контекста'),
        ),
      );
      return;
    }
    if ((_contextStrategy == DialogContextStrategy.slidingWindow ||
            _contextStrategy == DialogContextStrategy.stickyFacts) &&
        (recentMessagesLimit == null || recentMessagesLimit < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Введите корректное число последних сообщений'),
        ),
      );
      return;
    }
    if (_contextStrategy == DialogContextStrategy.fullHistory &&
        _enableContextCompression &&
        (uncompressedMessagesCount == null || uncompressedMessagesCount < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Введите корректное число последних несжатых сообщений',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).pop(
      ChatRequestSettings(
        model: _model,
        temperature: OpenAiChatService.normalizedTemperatureForModel(
          _model,
          _temperature,
        ),
        maxTokens: maxTokens,
        systemPrompt: _systemPromptController.text.trim(),
        enforceContextWindowLimit: _enforceContextWindowLimit,
        contextStrategy: _contextStrategy,
        recentMessagesLimit: recentMessagesLimit ?? 12,
        enableContextCompression:
            _contextStrategy == DialogContextStrategy.fullHistory
            ? _enableContextCompression
            : false,
        uncompressedMessagesCount: uncompressedMessagesCount ?? 4,
        contextWindowLimit: contextWindowLimit,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final supportsCustomTemperature =
        OpenAiChatService.supportsCustomTemperature(_model);

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки чата')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _model,
            decoration: const InputDecoration(
              labelText: 'Модель',
              border: OutlineInputBorder(),
            ),
            items: OpenAiChatService.supportedModels
                .map(
                  (model) => DropdownMenuItem<String>(
                    value: model,
                    child: Text(model),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value == null) {
                return;
              }
              setState(() {
                _model = value;
                _temperature = OpenAiChatService.normalizedTemperatureForModel(
                  value,
                  _temperature,
                );
              });
            },
          ),
          const SizedBox(height: 16),
          Text('Temperature', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            _temperature.toStringAsFixed(1),
            style: theme.textTheme.bodyMedium,
          ),
          Slider(
            value: _temperature,
            min: 0,
            max: 2,
            divisions: 20,
            label: _temperature.toStringAsFixed(1),
            onChanged: supportsCustomTemperature
                ? (value) {
                    setState(() {
                      _temperature = value;
                    });
                  }
                : null,
          ),
          if (!supportsCustomTemperature) ...[
            const SizedBox(height: 8),
            Text(
              'Для выбранной модели поддерживается только temperature = 1.',
              style: theme.textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _maxTokensController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Ограничение токенов',
              hintText: 'Например, 1000',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _contextStrategy,
            decoration: const InputDecoration(
              labelText: 'Стратегия управления контекстом',
              border: OutlineInputBorder(),
            ),
            items: DialogContextStrategy.values
                .map(
                  (strategy) => DropdownMenuItem<String>(
                    value: strategy,
                    child: Text(DialogContextStrategy.label(strategy)),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value == null) {
                return;
              }
              setState(() {
                _contextStrategy = value;
              });
            },
          ),
          if (_contextStrategy == DialogContextStrategy.slidingWindow) ...[
            const SizedBox(height: 8),
            Text(
              'В контекст будут отправляться только последние N сообщений. Всё остальное будет отброшено.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_contextStrategy == DialogContextStrategy.stickyFacts) ...[
            const SizedBox(height: 8),
            Text(
              'Приложение будет поддерживать отдельный блок facts и отправлять его вместе с последними N сообщениями.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_contextStrategy == DialogContextStrategy.branching) ...[
            const SizedBox(height: 8),
            Text(
              'Станут доступны checkpoints и создание независимых веток диалога.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_contextStrategy == DialogContextStrategy.slidingWindow ||
              _contextStrategy == DialogContextStrategy.stickyFacts) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _recentMessagesLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Сколько последних сообщений хранить в контексте',
                hintText: 'Например, 12',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _systemPromptController,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: 'Системный промт',
              hintText: 'Введите правила для ответов этого чата',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _enforceContextWindowLimit,
            title: const Text('Принудительно ограничивать окно контекста'),
            subtitle: Text(
              'Если включено, приложение отправляет в модель только ту часть истории, которая помещается в окно контекста. Лимит модели: ${OpenAiChatService.contextWindowForModel(_model)} токенов.',
            ),
            onChanged: (value) {
              setState(() {
                _enforceContextWindowLimit = value;
              });
            },
          ),
          if (_contextStrategy == DialogContextStrategy.fullHistory) ...[
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _enableContextCompression,
              title: const Text('Включить сжатие контекста'),
              subtitle: const Text(
                'После ручного сжатия приложение будет отправлять итоговый summary и последние сообщения без сжатия.',
              ),
              onChanged: (value) {
                setState(() {
                  _enableContextCompression = value;
                });
              },
            ),
            if (_enableContextCompression) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _uncompressedMessagesCountController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Сколько последних сообщений не сжимать',
                  hintText: 'Например, 4',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
          if (_enforceContextWindowLimit) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _contextWindowLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Лимит окна контекста',
                hintText:
                    'Пусто = лимит модели (${OpenAiChatService.contextWindowForModel(_model)})',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Эти настройки будут использоваться только для текущего чата.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _saveSettings,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Сохранить'),
            ),
          ),
        ],
      ),
    );
  }
}

class LogsScreen extends StatelessWidget {
  const LogsScreen({super.key, required this.chatTitle, required this.logs});

  final String chatTitle;
  final List<ChatLogRecord> logs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text('Логи: $chatTitle')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: logs.isEmpty
            ? Center(
                child: Text(
                  'Логи пока пустые.',
                  style: theme.textTheme.bodyLarge,
                ),
              )
            : ListView.separated(
                itemCount: logs.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final log = logs[index];
                  return LogEntryCard(log: log);
                },
              ),
      ),
    );
  }
}

class LogEntryCard extends StatelessWidget {
  const LogEntryCard({super.key, required this.log});

  final ChatLogRecord log;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = log.isError
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.primaryContainer;
    final statusTextColor = log.isError
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onPrimaryContainer;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  log.isError ? 'Ошибка' : 'Успех',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: statusTextColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                _formatDateTime(log.createdAt),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          LogSection(title: 'Промт', content: log.prompt),
          const SizedBox(height: 12),
          LogSection(
            title: 'Параметры',
            content:
                'Model: ${log.settings.model}\nTemperature: ${log.settings.temperature.toStringAsFixed(1)}\nMax tokens: ${log.settings.maxTokens}\nContext strategy: ${DialogContextStrategy.label(log.settings.contextStrategy)}\nRecent messages limit: ${log.settings.recentMessagesLimit}\nSystem prompt: ${log.settings.systemPrompt.trim().isEmpty ? 'не задан' : 'задан'}\nForce context limit: ${log.settings.enforceContextWindowLimit ? 'on' : 'off'}\nContext window limit: ${log.settings.contextWindowLimit ?? OpenAiChatService.contextWindowForModel(log.settings.model)}\nContext compression: ${log.settings.enableContextCompression ? 'on' : 'off'}\nUncompressed last messages: ${log.settings.uncompressedMessagesCount}',
          ),
          const SizedBox(height: 12),
          LogSection(
            title: log.isError ? 'Ошибка ответа' : 'Ответ',
            content: log.response,
          ),
          if (log.stats != null) ...[
            const SizedBox(height: 12),
            LogSection(title: 'Статистика', content: _formatStats(log.stats!)),
          ],
        ],
      ),
    );
  }

  String _formatStats(ChatResponseStats stats) {
    final parts = <String>['Время: ${_formatDuration(stats.elapsed)}'];

    if (stats.promptTokens != null) {
      parts.add('Prompt tokens: ${stats.promptTokens}');
    }
    if (stats.completionTokens != null) {
      parts.add('Completion tokens: ${stats.completionTokens}');
    }
    if (stats.totalTokens != null) {
      parts.add('Total tokens: ${stats.totalTokens}');
    }

    return parts.join('\n');
  }

  String _formatDuration(Duration duration) {
    final milliseconds = duration.inMilliseconds;
    if (milliseconds < 1000) {
      return '$milliseconds мс';
    }

    return '${(milliseconds / 1000).toStringAsFixed(2)} с';
  }

  String _formatDateTime(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final year = value.year.toString();
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final second = value.second.toString().padLeft(2, '0');
    return '$day.$month.$year $hour:$minute:$second';
  }
}

class LogSection extends StatelessWidget {
  const LogSection({super.key, required this.title, required this.content});

  final String title;
  final String content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(content, style: theme.textTheme.bodyMedium),
        ),
      ],
    );
  }
}

class FactsCard extends StatelessWidget {
  const FactsCard({super.key, required this.facts});

  final Map<String, String> facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = facts.entries.toList()
      ..sort((left, right) => left.key.compareTo(right.key));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Facts', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ...entries.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RichText(
                text: TextSpan(
                  style: theme.textTheme.bodyMedium,
                  children: [
                    TextSpan(
                      text: '${entry.key}: ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: entry.value),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.taskNumber,
    required this.task,
    required this.isActive,
    required this.onDelete,
  });

  final int taskNumber;
  final ChatTaskRecord task;
  final bool isActive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor = task.isCompleted
        ? theme.colorScheme.secondaryContainer
        : isActive
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surface;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Задание #$taskNumber',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Icon(
                task.isCompleted
                    ? Icons.check_circle_outline
                    : isActive
                    ? Icons.hourglass_top_outlined
                    : Icons.radio_button_unchecked,
                size: 18,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(task.text, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Text(
            task.isCompleted
                ? 'Статус: выполнено'
                : isActive
                ? 'Статус: в работе'
                : 'Статус: ожидает',
            style: theme.textTheme.bodySmall,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                onPressed: onDelete,
                tooltip: 'Удалить задание',
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ContextSummaryCard extends StatefulWidget {
  const ContextSummaryCard({super.key, required this.summary});

  final String summary;

  @override
  State<ContextSummaryCard> createState() => _ContextSummaryCardState();
}

class _ContextSummaryCardState extends State<ContextSummaryCard> {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final markdownStyleSheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      code: theme.textTheme.bodyMedium?.copyWith(
        fontFamily: 'monospace',
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
      ),
      codeblockDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Сжатый контекст', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scrollController,
                child: MarkdownBody(
                  data: widget.summary,
                  selectable: true,
                  styleSheet: markdownStyleSheet,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ConversationMessageCard extends StatefulWidget {
  const ConversationMessageCard({
    super.key,
    required this.message,
    required this.onCopy,
    required this.onDelete,
  });

  final ChatMessageRecord message;
  final VoidCallback onCopy;
  final VoidCallback onDelete;

  @override
  State<ConversationMessageCard> createState() =>
      _ConversationMessageCardState();
}

class _ConversationMessageCardState extends State<ConversationMessageCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAssistant = widget.message.role == 'assistant';

    return Align(
      alignment: isAssistant ? Alignment.centerLeft : Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isAssistant
                ? theme.colorScheme.surface
                : theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: isAssistant
              ? _AssistantMessageBody(
                  message: widget.message,
                  isExpanded: _isExpanded,
                  onToggleExpanded: () {
                    setState(() {
                      _isExpanded = !_isExpanded;
                    });
                  },
                  onCopy: widget.onCopy,
                  onDelete: widget.onDelete,
                )
              : _UserMessageBody(
                  message: widget.message,
                  onCopy: widget.onCopy,
                  onDelete: widget.onDelete,
                ),
        ),
      ),
    );
  }
}

class _UserMessageBody extends StatelessWidget {
  const _UserMessageBody({
    required this.message,
    required this.onCopy,
    required this.onDelete,
  });

  final ChatMessageRecord message;
  final VoidCallback onCopy;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Вы', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SelectableText(message.text, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              onPressed: onCopy,
              tooltip: 'Копировать',
              icon: const Icon(Icons.content_copy_outlined),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ],
    );
  }
}

class _AssistantMessageBody extends StatelessWidget {
  const _AssistantMessageBody({
    required this.message,
    required this.isExpanded,
    required this.onToggleExpanded,
    required this.onCopy,
    required this.onDelete,
  });

  final ChatMessageRecord message;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;
  final VoidCallback onCopy;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyLarge ?? const TextStyle();
    final markdownStyleSheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: textStyle,
      code: theme.textTheme.bodyMedium?.copyWith(
        fontFamily: 'monospace',
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
      ),
      codeblockDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      blockquoteDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(color: theme.colorScheme.primary, width: 3),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final lineHeight =
            (textStyle.fontSize ?? 16) * (textStyle.height ?? 1.4);
        final collapsedHeight = lineHeight * 4 + 12;
        final textPainter = TextPainter(
          text: TextSpan(text: message.text, style: textStyle),
          maxLines: 4,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth - 28);
        final canExpand = textPainter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ассистент', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: isExpanded
                  ? MarkdownBody(
                      data: message.text,
                      selectable: true,
                      styleSheet: markdownStyleSheet,
                    )
                  : ClipRect(
                      child: SizedBox(
                        height: canExpand ? collapsedHeight : null,
                        child: SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          child: MarkdownBody(
                            data: message.text,
                            selectable: true,
                            styleSheet: markdownStyleSheet,
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            if (message.stats != null) ...[
              MessageStats(stats: message.stats!),
              const SizedBox(height: 8),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  onPressed: canExpand ? onToggleExpanded : null,
                  tooltip: isExpanded ? 'Свернуть' : 'Развернуть',
                  icon: Icon(
                    isExpanded ? Icons.unfold_less : Icons.unfold_more,
                  ),
                ),
                IconButton(
                  onPressed: onCopy,
                  tooltip: 'Копировать',
                  icon: const Icon(Icons.content_copy_outlined),
                ),
                IconButton(
                  onPressed: onDelete,
                  tooltip: 'Удалить',
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class MessageStats extends StatelessWidget {
  const MessageStats({super.key, required this.stats});

  final ChatResponseStats stats;

  String _formatDuration(Duration duration) {
    final milliseconds = duration.inMilliseconds;
    if (milliseconds < 1000) {
      return '$milliseconds мс';
    }

    return '${(milliseconds / 1000).toStringAsFixed(2)} с';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parts = <String>['Время: ${_formatDuration(stats.elapsed)}'];

    if (stats.promptTokens != null) {
      parts.add('Prompt: ${stats.promptTokens}');
    }
    if (stats.completionTokens != null) {
      parts.add('Completion: ${stats.completionTokens}');
    }
    if (stats.totalTokens != null) {
      parts.add('Всего токенов: ${stats.totalTokens}');
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(parts.join('  |  '), style: theme.textTheme.bodySmall),
    );
  }
}

class ChatSummaryStats {
  const ChatSummaryStats({
    required this.totalElapsed,
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    required this.responsesCount,
  });

  final Duration totalElapsed;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int responsesCount;

  bool get hasData {
    return responsesCount > 0 ||
        totalElapsed.inMilliseconds > 0 ||
        promptTokens > 0 ||
        completionTokens > 0 ||
        totalTokens > 0;
  }

  factory ChatSummaryStats.fromLogs(List<ChatLogRecord> logs) {
    var totalElapsedMs = 0;
    var promptTokens = 0;
    var completionTokens = 0;
    var totalTokens = 0;
    var responsesCount = 0;

    for (final log in logs) {
      final stats = log.stats;
      if (stats == null) {
        continue;
      }

      totalElapsedMs += stats.elapsed.inMilliseconds;
      promptTokens += stats.promptTokens ?? 0;
      completionTokens += stats.completionTokens ?? 0;
      totalTokens += stats.totalTokens ?? 0;
      responsesCount++;
    }

    return ChatSummaryStats(
      totalElapsed: Duration(milliseconds: totalElapsedMs),
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
      responsesCount: responsesCount,
    );
  }
}

class ChatSummaryStatsCard extends StatelessWidget {
  const ChatSummaryStatsCard({super.key, required this.stats});

  final ChatSummaryStats stats;

  String _formatDuration(Duration duration) {
    final milliseconds = duration.inMilliseconds;
    if (milliseconds < 1000) {
      return '$milliseconds мс';
    }

    return '${(milliseconds / 1000).toStringAsFixed(2)} с';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parts = <String>[
      'Ответов: ${stats.responsesCount}',
      'Общее время: ${_formatDuration(stats.totalElapsed)}',
      'Prompt: ${stats.promptTokens}',
      'Completion: ${stats.completionTokens}',
      'Всего токенов: ${stats.totalTokens}',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(parts.join('  |  '), style: theme.textTheme.bodyMedium),
    );
  }
}
