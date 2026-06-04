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
  bool _isLoading = false;
  int _nextMessageId = 1;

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

  Future<void> _sendPrompt() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty || _isLoading) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
    });
    _promptController.clear();

    try {
      final response = await _chatService.sendPrompt(prompt);
      if (!mounted) {
        return;
      }

      _addResponse(response.text, stats: response.stats);
      await _scrollToBottom();
    } catch (error) {
      if (!mounted) {
        return;
      }

      _addResponse('Ошибка: $error');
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
      appBar: AppBar(title: const Text('AI Manager')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ответ ChatGPT', style: theme.textTheme.titleLarge),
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
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minHeight: 0,
                            maxHeight: double.infinity,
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
