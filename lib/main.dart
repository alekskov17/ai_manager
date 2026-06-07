import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'openai_chat_service.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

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
      home: const PromptScreen(),
    );
  }
}

class ChatMessage {
  const ChatMessage({required this.id, required this.text, this.stats});

  final int id;
  final String text;
  final ChatResponseStats? stats;
}

class ChatLogEntry {
  const ChatLogEntry({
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
}

class PromptScreen extends StatefulWidget {
  const PromptScreen({super.key});

  @override
  State<PromptScreen> createState() => _PromptScreenState();
}

class _PromptScreenState extends State<PromptScreen> {
  final _promptController = TextEditingController();
  final _chatService = OpenAiChatService();
  final _scrollController = ScrollController();

  final List<ChatMessage> _responses = [];
  final List<ChatLogEntry> _logs = [];
  bool _isLoading = false;
  int _nextMessageId = 1;
  int _nextLogId = 1;
  ChatRequestSettings _settings = OpenAiChatService.defaultSettings();

  @override
  void dispose() {
    _promptController.dispose();
    _scrollController.dispose();
    super.dispose();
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

  void _addResponse(String text, {ChatResponseStats? stats}) {
    setState(() {
      _responses.add(
        ChatMessage(id: _nextMessageId++, text: text, stats: stats),
      );
    });
  }

  void _addLog({
    required String prompt,
    required ChatRequestSettings settings,
    required String response,
    ChatResponseStats? stats,
    String? error,
  }) {
    setState(() {
      _logs.insert(
        0,
        ChatLogEntry(
          id: _nextLogId++,
          createdAt: DateTime.now(),
          prompt: prompt,
          settings: settings,
          response: response,
          stats: stats,
          error: error,
        ),
      );
    });
  }

  Future<void> _openSettings() async {
    final settings = await Navigator.of(context).push<ChatRequestSettings>(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(initialSettings: _settings),
      ),
    );

    if (settings == null || !mounted) {
      return;
    }

    setState(() {
      _settings = settings;
    });
  }

  Future<void> _openLogs() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            LogsScreen(logs: List<ChatLogEntry>.unmodifiable(_logs)),
      ),
    );
  }

  Future<void> _sendPrompt() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty || _isLoading) {
      return;
    }

    final requestSettings = _settings;

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
    });
    _promptController.clear();

    try {
      final response = await _chatService.sendPrompt(
        prompt,
        settings: requestSettings,
      );
      if (!mounted) {
        return;
      }

      _addResponse(response.text, stats: response.stats);
      _addLog(
        prompt: prompt,
        settings: requestSettings,
        response: response.text,
        stats: response.stats,
      );
      await _scrollToBottom();
    } catch (error) {
      if (!mounted) {
        return;
      }

      final message = 'Ошибка: $error';
      _addResponse(message);
      _addLog(
        prompt: prompt,
        settings: requestSettings,
        response: message,
        error: error.toString(),
      );
      await _scrollToBottom();
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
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

  void _deleteMessage(int id) {
    setState(() {
      _responses.removeWhere((message) => message.id == id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Manager'),
        actions: [
          IconButton(
            onPressed: _openLogs,
            tooltip: 'Логи',
            icon: const Icon(Icons.history_outlined),
          ),
          IconButton(
            onPressed: _openSettings,
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ответ ChatGPT', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'Model: ${_settings.model}  |  Temperature: ${_settings.temperature.toStringAsFixed(1)}  |  Max tokens: ${_settings.maxTokens}  |  Логов: ${_logs.length}',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: _responses.isEmpty
                      ? Center(
                          child: Text(
                            'Ответы ChatGPT появятся здесь.',
                            style: theme.textTheme.bodyLarge,
                          ),
                        )
                      : Scrollbar(
                          controller: _scrollController,
                          thumbVisibility: true,
                          child: ListView.separated(
                            controller: _scrollController,
                            itemCount: _responses.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final message = _responses[index];
                              return ChatMessageCard(
                                key: ValueKey(message.id),
                                message: message,
                                onCopy: () => _copyMessage(message.text),
                                onDelete: () => _deleteMessage(message.id),
                              );
                            },
                          ),
                        ),
                ),
              ),
              if (_isLoading) ...[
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
                  onPressed: _isLoading ? null : _sendPrompt,
                  icon: const Icon(Icons.send),
                  label: Text(_isLoading ? 'Отправляется...' : 'Отправить'),
                ),
              ),
            ],
          ),
        ),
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
  late double _temperature;
  late final TextEditingController _maxTokensController;

  @override
  void initState() {
    super.initState();
    _model = widget.initialSettings.model;
    _temperature = widget.initialSettings.temperature;
    _maxTokensController = TextEditingController(
      text: widget.initialSettings.maxTokens.toString(),
    );
  }

  @override
  void dispose() {
    _maxTokensController.dispose();
    super.dispose();
  }

  void _saveSettings() {
    final maxTokens = int.tryParse(_maxTokensController.text.trim());
    if (maxTokens == null || maxTokens <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите корректное ограничение токенов')),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final supportsCustomTemperature =
        OpenAiChatService.supportsCustomTemperature(_model);

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  _temperature =
                      OpenAiChatService.normalizedTemperatureForModel(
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
            Text(
              'Новые значения будут применяться ко всем следующим запросам.',
              style: theme.textTheme.bodyMedium,
            ),
            const Spacer(),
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
      ),
    );
  }
}

class LogsScreen extends StatelessWidget {
  const LogsScreen({super.key, required this.logs});

  final List<ChatLogEntry> logs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Логи запросов')),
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
                  return _LogEntryCard(log: log);
                },
              ),
      ),
    );
  }
}

class _LogEntryCard extends StatelessWidget {
  const _LogEntryCard({required this.log});

  final ChatLogEntry log;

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
          _LogSection(title: 'Промт', content: log.prompt),
          const SizedBox(height: 12),
          _LogSection(
            title: 'Параметры',
            content:
                'Model: ${log.settings.model}\nTemperature: ${log.settings.temperature.toStringAsFixed(1)}\nMax tokens: ${log.settings.maxTokens}',
          ),
          const SizedBox(height: 12),
          _LogSection(
            title: log.isError ? 'Ошибка ответа' : 'Ответ',
            content: log.response,
          ),
          if (log.stats != null) ...[
            const SizedBox(height: 12),
            _LogSection(title: 'Статистика', content: _formatStats(log.stats!)),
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

class _LogSection extends StatelessWidget {
  const _LogSection({required this.title, required this.content});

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

class ChatMessageCard extends StatefulWidget {
  const ChatMessageCard({
    super.key,
    required this.message,
    required this.onCopy,
    required this.onDelete,
  });

  final ChatMessage message;
  final VoidCallback onCopy;
  final VoidCallback onDelete;

  @override
  State<ChatMessageCard> createState() => _ChatMessageCardState();
}

class _ChatMessageCardState extends State<ChatMessageCard> {
  static const _collapsedMaxLines = 4;
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textStyle = theme.textTheme.bodyLarge ?? const TextStyle();
        final lineHeight =
            (textStyle.fontSize ?? 16) * (textStyle.height ?? 1.4);
        final collapsedHeight = lineHeight * _collapsedMaxLines + 12;
        final textPainter = TextPainter(
          text: TextSpan(text: widget.message.text, style: textStyle),
          maxLines: _collapsedMaxLines,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth - 28);

        final canExpand = textPainter.didExceedMaxLines;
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

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: _isExpanded
                    ? MarkdownBody(
                        data: widget.message.text,
                        selectable: true,
                        styleSheet: markdownStyleSheet,
                      )
                    : ClipRect(
                        child: SizedBox(
                          height: canExpand ? collapsedHeight : null,
                          child: SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            child: MarkdownBody(
                              data: widget.message.text,
                              selectable: true,
                              styleSheet: markdownStyleSheet,
                            ),
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 8),
              if (widget.message.stats != null) ...[
                _MessageStats(stats: widget.message.stats!),
                const SizedBox(height: 8),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: canExpand
                        ? () {
                            setState(() {
                              _isExpanded = !_isExpanded;
                            });
                          }
                        : null,
                    tooltip: _isExpanded ? 'Свернуть' : 'Развернуть',
                    icon: Icon(
                      _isExpanded ? Icons.unfold_less : Icons.unfold_more,
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onCopy,
                    tooltip: 'Копировать',
                    icon: const Icon(Icons.content_copy_outlined),
                  ),
                  IconButton(
                    onPressed: widget.onDelete,
                    tooltip: 'Удалить',
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MessageStats extends StatelessWidget {
  const _MessageStats({required this.stats});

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
