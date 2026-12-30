import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/streaming_cursor.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
class _ChatMessage {
  _ChatMessage({
    required this.isUser,
    required this.text,
  });

  final bool isUser;
  String text;
}

/// Chat page that interacts with the local Gemma model + DuckDB schema
/// and persists conversations/topics per user in `core_django`.
class AiChatView extends StatefulWidget {
  const AiChatView({
    super.key,
    required this.authClient,
  });

  final CoreDjangoClient authClient;

  @override
  State<AiChatView> createState() => _AiChatViewState();
}

class _AiChatViewState extends State<AiChatView> {
  late final AnalyticsFastApiClient _apiClient;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, Object?>> _conversations = const [];
  int? _activeConversationId;
  String _activeTopic = 'Nova Conversa';

  final List<_ChatMessage> _messages = [
    _ChatMessage(
      isUser: false,
      text:
          'Olá! Sou o assistente **Gemma** conectado ao repositório DuckDB. '
          'Pergunte sobre as tabelas, colunas ou peça consultas SQL.',
    ),
  ];

  bool _sending = false;

  static const List<String> _suggestions = [
    'Quais tabelas e colunas existem na base?',
    'Crie uma consulta SQL para listar os top 10 programas por preço.',
    'Como posso cruzar os dados da tabela consolidados?',
  ];

  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (widget.authClient.isAuthenticated) {
      _loadConversations();
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadConversations() async {
    try {
      final list = await widget.authClient.getChatConversations();
      if (!mounted) return;
      setState(() => _conversations = list);
    } catch (_) {}
  }

  void _startNewConversation() {
    setState(() {
      _activeConversationId = null;
      _activeTopic = 'Nova Conversa';
      _messages
        ..clear()
        ..add(
          _ChatMessage(
            isUser: false,
            text:
                'Olá! Sou o assistente **Gemma** conectado ao repositório DuckDB. '
                'Pergunte sobre as tabelas, colunas ou peça consultas SQL.',
          ),
        );
    });
  }

  void _selectConversation(Map<String, Object?> conv) {
    final rawMsgs = (conv['messages'] as List<dynamic>? ?? const [])
        .map((e) => (e as Map).cast<String, Object?>())
        .toList();
    setState(() {
      _activeConversationId = conv['id'] as int?;
      _activeTopic = (conv['topic'] as String?) ?? 'Conversa';
      _messages
        ..clear()
        ..addAll(
          rawMsgs.map(
            (m) => _ChatMessage(
              isUser: m['role'] == 'user',
              text: (m['content'] as String?) ?? '',
            ),
          ),
        );
    });
    _scrollToBottom();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    if (!_apiClient.isAuthenticated) {
      setState(() {
        _messages.add(
          _ChatMessage(
            isUser: false,
            text: 'Faça login primeiro para consultar o assistente.',
          ),
        );
      });
      return;
    }

    if (preset == null) _inputController.clear();
    final history = _messages
        .where((m) => m.text.isNotEmpty)
        .map(
          (m) => <String, String>{
            'role': m.isUser ? 'user' : 'assistant',
            'content': m.text,
          },
        )
        .toList();

    final assistantMsg = _ChatMessage(isUser: false, text: '');
    setState(() {
      _messages.add(_ChatMessage(isUser: true, text: text));
      _messages.add(assistantMsg);
      _sending = true;
    });
    _scrollToBottom();

    // Ensure conversation exists in core_django and save user message
    try {
      if (_activeConversationId == null) {
        final topic = text.length > 60 ? '${text.substring(0, 60)}...' : text;
        final created = await widget.authClient.createChatConversation(topic);
        _activeConversationId = created['id'] as int?;
        _activeTopic = topic;
      }
      if (_activeConversationId != null) {
        await widget.authClient.addChatMessage(
          conversationId: _activeConversationId!,
          role: 'user',
          content: text,
        );
        await _loadConversations();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível salvar a mensagem: $e')),
        );
      }
    }

    try {
      await for (final chunk in _apiClient.askGemmaStream(
        text,
        history: history,
      )) {
        if (!mounted) return;
        setState(() {
          assistantMsg.text += chunk;
        });
        _scrollToBottom();
      }
      if (mounted && assistantMsg.text.isEmpty) {
        setState(() {
          assistantMsg.text = 'Sem resposta do modelo.';
        });
      }
      if (_activeConversationId != null && assistantMsg.text.isNotEmpty) {
        try {
          await widget.authClient.addChatMessage(
            conversationId: _activeConversationId!,
            role: 'assistant',
            content: assistantMsg.text,
          );
          await _loadConversations();
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Não foi possível salvar a resposta: $e')),
            );
          }
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        assistantMsg.text = 'Erro: ${AppMessaging.extractMessage(e)}';
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 260,
            child: Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(AppTokens.space12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            AppLocalizations.tr('Conversas'),
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        IconButton(
                          tooltip: AppLocalizations.tr('Nova conversa'),
                          onPressed: _startNewConversation,
                          icon: const Icon(Icons.add_comment_outlined, size: 18),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: _conversations.isEmpty
                        ? Center(
                            child: Padding(
                              padding: EdgeInsets.all(AppTokens.space12),
                              child: Text(
                                AppLocalizations.tr('Nenhuma conversa salva.'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _conversations.length,
                            itemBuilder: (context, index) {
                              final conv = _conversations[index];
                              final id = conv['id'] as int?;
                              final isSelected = id == _activeConversationId;
                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                leading: const Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 16,
                                ),
                                title: Text(
                                  '${conv['topic']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  tooltip: AppLocalizations.tr('Excluir'),
                                  icon: const Icon(Icons.delete_outline, size: 16),
                                  onPressed: id == null
                                      ? null
                                      : () async {
                                          await widget.authClient
                                              .deleteChatConversation(id);
                                          if (isSelected) {
                                            _startNewConversation();
                                          }
                                          await _loadConversations();
                                        },
                                ),
                                onTap: () => _selectConversation(conv),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppTokens.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Chat Analítico (Gemma + MCP) • $_activeTopic',
                  style: theme.textTheme.headlineSmall,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppTokens.space4),
                Text(
                  AppLocalizations.tr('Faça perguntas em linguagem natural sobre as tabelas do DuckDB.'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppTokens.space12),
                Wrap(
                  spacing: AppTokens.space8,
                  runSpacing: AppTokens.space8,
                  children: [
                    for (final s in _suggestions)
                      ActionChip(
                        label: Text(s),
                        onPressed: _sending ? null : () => _send(s),
                      ),
                  ],
                ),
                const SizedBox(height: AppTokens.space12),
                Expanded(
                  child: Card(
                    child: ListView.separated(
                      controller: _scrollController,
                      padding: AppTokens.cardPadding,
                      itemCount: _messages.length + (_sending ? 1 : 0),
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppTokens.space12),
                      itemBuilder: (context, index) {
                        if (index == _messages.length) {
                          return Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                              SizedBox(width: AppTokens.space8),
                              Text(AppLocalizations.tr('Gemma está pensando...')),
                            ],
                          );
                        }

                        final msg = _messages[index];
                        final isStreamingLast =
                            _sending && !msg.isUser && index == _messages.length - 1;
                        return Align(
                          alignment: msg.isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: Container(
                              padding: const EdgeInsets.all(AppTokens.space12),
                              decoration: BoxDecoration(
                                color: msg.isUser
                                    ? theme.colorScheme.primaryContainer
                                    : theme.colorScheme.surfaceContainerHighest,
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                              ),
                              child: msg.isUser
                                  ? SelectableText(
                                      msg.text,
                                      style: TextStyle(
                                        color: theme
                                            .colorScheme.onPrimaryContainer,
                                      ),
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SelectionArea(
                                          child: GptMarkdown(
                                            msg.text,
                                            useDollarSignsForLatex: true,
                                          ),
                                        ),
                                        if (isStreamingLast)
                                          const StreamingCursor(),
                                      ],
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.space12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inputController,
                        decoration: InputDecoration(
                          hintText: AppLocalizations.tr('Pergunte algo sobre os dados...'),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: AppTokens.space8),
                    FilledButton.icon(
                      onPressed: _sending ? null : () => _send(),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(AppLocalizations.tr('Enviar')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
