import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/ai_chat_service.dart';
import '../services/voice_service.dart';
import '../state/home_store.dart';
import 'elly_logos.dart';

class _ChatMessage {
  final String role;
  final String content;

  const _ChatMessage({required this.role, required this.content});
}

Future<void> showEllyPortal(BuildContext context, {String? initialCommand}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => EllyPortalSheet(initialCommand: initialCommand),
  );
}

class EllyPortalSheet extends StatefulWidget {
  final String? initialCommand;

  const EllyPortalSheet({super.key, this.initialCommand});

  @override
  State<EllyPortalSheet> createState() => _EllyPortalSheetState();
}

class _EllyPortalSheetState extends State<EllyPortalSheet> {
  static const _chips = [
    'Turn off all lights',
    'Set bedroom AC to 23 degrees',
    'Activate energy saver mode',
    'Activate night mode',
  ];

  final _voice = VoiceService();
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final List<_ChatMessage> _messages = [
    const _ChatMessage(
      role: 'assistant',
      content:
          "Hi, I'm ELLY. Ask me anything or tell me what to do, like turning off the lights or setting the AC.",
    ),
  ];

  bool _listening = false;
  bool _thinking = false;
  bool _voiceReplies = true;
  String _heard = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialCommand != null && widget.initialCommand!.isNotEmpty) {
      Future.microtask(() => _sendMessage(widget.initialCommand!));
    }
  }

  @override
  void dispose() {
    _voice.stopListening();
    _voice.stopSpeaking();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage(String raw) async {
    final value = raw.trim();
    if (value.isEmpty || _thinking) return;

    _inputCtrl.clear();
    setState(() {
      _heard = '';
      _thinking = true;
      _messages.add(_ChatMessage(role: 'user', content: value));
    });
    _scrollToBottom();

    final store = context.read<HomeStore>();
    final history = _messages
        .map((m) => {'role': m.role, 'content': m.content})
        .toList();

    final reply = await AiChatService.sendMessage(
      prompt: value,
      history: history,
      state: store.state,
      runVoiceCommand: store.runVoiceCommand,
    );

    if (!mounted) return;
    setState(() {
      _thinking = false;
      _messages.add(_ChatMessage(role: 'assistant', content: reply.reply));
    });
    _scrollToBottom();

    if (_voiceReplies) {
      _voice.speak(reply.reply, emotion: reply.emotion);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _voice.stopListening();
      setState(() => _listening = false);
      if (_heard.trim().isNotEmpty) {
        _sendMessage(_heard.trim());
      }
      return;
    }

    setState(() {
      _heard = '';
      _listening = true;
    });
    await _voice.startListening(
      onResult: (words, isFinal) {
        if (!mounted) return;
        setState(() => _heard = words);
        if (isFinal && words.trim().isNotEmpty) {
          setState(() => _listening = false);
          _sendMessage(words.trim());
        }
      },
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _listening = false);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final primary = Theme.of(context).colorScheme.primary;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return Container(
      height: MediaQuery.of(context).size.height * 0.92,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
            child: Row(
              children: [
                const EllyMark(size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ELLY',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'AI Control Portal',
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _voiceReplies = !_voiceReplies),
                  icon: Icon(
                    _voiceReplies
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    color: muted,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: muted),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Theme.of(context).dividerColor),
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(18),
              itemCount: _messages.length + (_thinking ? 1 : 0) + (_listening ? 1 : 0),
              itemBuilder: (context, idx) {
                if (idx < _messages.length) {
                  final m = _messages[idx];
                  final isUser = m.role == 'user';
                  if (isUser) {
                    return Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12, left: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: primary,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(20),
                            topRight: Radius.circular(20),
                            bottomLeft: Radius.circular(20),
                            bottomRight: Radius.circular(4),
                          ),
                        ),
                        child: Text(
                          m.content,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                        ),
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14, right: 32),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const EllyMark(size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            m.content,
                            style: const TextStyle(fontSize: 14, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                if (_thinking && idx == _messages.length) {
                  return Row(
                    children: [
                      const EllyMark(size: 28),
                      const SizedBox(width: 10),
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text('ELLY is thinking...', style: TextStyle(color: muted)),
                    ],
                  );
                }

                return Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      _heard.isEmpty ? 'Listening...' : _heard,
                      style: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: muted,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _chips
                        .map(
                          (c) => Padding(
                            padding: const EdgeInsets.only(right: 8, bottom: 10),
                            child: ActionChip(
                              label: Text(c, style: const TextStyle(fontSize: 12)),
                              onPressed: _thinking ? null : () => _sendMessage(c),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
                Row(
                  children: [
                    IconButton.filled(
                      onPressed: _toggleMic,
                      style: IconButton.styleFrom(
                        backgroundColor: _listening
                            ? primary
                            : primary.withValues(alpha: 0.15),
                        foregroundColor: _listening ? Colors.white : primary,
                      ),
                      icon: Icon(_listening ? Icons.mic : Icons.mic_none_rounded),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        onSubmitted: _sendMessage,
                        decoration: InputDecoration(
                          hintText: 'Ask ELLY... e.g. "Set bedroom AC to 23"',
                          isDense: true,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _thinking
                          ? null
                          : () => _sendMessage(_inputCtrl.text),
                      icon: const Icon(Icons.subdirectory_arrow_left_rounded),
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
