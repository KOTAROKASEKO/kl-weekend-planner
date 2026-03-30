import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../models/destination_place_suggestion.dart';
import '../services/chat_destination_callable.dart';
import '../widgets/destination_place_carousel.dart';

class AiDestinationConsultScreen extends StatefulWidget {
  const AiDestinationConsultScreen({
    super.key,
    this.initialCurrentLocation = '',
  });

  final String initialCurrentLocation;

  @override
  State<AiDestinationConsultScreen> createState() =>
      _AiDestinationConsultScreenState();
}

class _AiDestinationConsultScreenState extends State<AiDestinationConsultScreen> {
  final _chatController = TextEditingController();
  final _destinationController = TextEditingController();
  late final TextEditingController _currentLocationController;
  final List<_ChatMessage> _messages = [
    _ChatMessage(
      role: _ChatRole.assistant,
      text:
          'Tell me what kind of weekend you want, and I will suggest destinations.\n\n'
          'You can mention:\n'
          '- travel time\n'
          '- budget level\n'
          '- vibe (nature, food, beach, etc.)',
    ),
  ];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _currentLocationController = TextEditingController(
      text: widget.initialCurrentLocation,
    );
  }

  @override
  void dispose() {
    _chatController.dispose();
    _destinationController.dispose();
    _currentLocationController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final prompt = _chatController.text.trim();
    if (prompt.isEmpty || _loading) return;

    setState(() {
      _loading = true;
      _messages.add(_ChatMessage(role: _ChatRole.user, text: prompt));
      _chatController.clear();
    });

    try {
      final response = await _fetchAiResponse(prompt);
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMessage(
            role: _ChatRole.assistant,
            text: response.text,
            places: response.places,
          ),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatMessage(
            role: _ChatRole.assistant,
            text:
                'I could not get a response right now. Please try again.\n\n'
                'Please check Cloud Functions deployment and logs.',
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<({String text, List<DestinationPlaceSuggestion> places})>
      _fetchAiResponse(String userPrompt) async {
    final history = _messages
        .where((m) => m.role != _ChatRole.system)
        .map((m) => {'role': m.role.value, 'text': m.text})
        .toList();
    final result = await callChatDestinationAssistant({
      'prompt': userPrompt,
      'currentLocation': _currentLocationController.text.trim(),
      'history': history,
    });
    final data = result.data;
    final text = (data is Map ? data['text'] : data)?.toString().trim() ?? '';
    final places = parseDestinationPlacesFromCallable(data);
    if (text.isEmpty && places.isEmpty) {
      throw StateError('Empty AI response');
    }
    return (text: text, places: places);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI destination assistant'),
        backgroundColor: colorScheme.inversePrimary,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  final isUser = message.role == _ChatRole.user;
                  return Align(
                    alignment:
                        isUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isUser
                            ? colorScheme.primaryContainer
                            : colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: isUser
                          ? Text(
                              message.text,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: colorScheme.onPrimaryContainer),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (message.text.isNotEmpty)
                                  MarkdownBody(
                                    data: message.text,
                                    shrinkWrap: true,
                                    selectable: true,
                                  ),
                                if (message.places.isNotEmpty) ...[
                                  if (message.text.isNotEmpty)
                                    const SizedBox(height: 12),
                                  DestinationPlaceCarousel(
                                    places: message.places,
                                  ),
                                ],
                              ],
                            ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _currentLocationController,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Current location',
                  hintText: 'Where are you now?',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _destinationController,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Destination to use',
                        hintText: 'Type or paste destination',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _destinationController.text.trim().isEmpty
                        ? null
                        : () => Navigator.of(context)
                            .pop<String>(_destinationController.text.trim()),
                    child: const Text('Use'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatController,
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: 'Ask AI where to travel...',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _loading ? null : _sendMessage,
                    icon: _loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _ChatRole { user, assistant, system }

class _ChatMessage {
  _ChatMessage({
    required this.role,
    required this.text,
    this.places = const [],
  });

  final _ChatRole role;
  final String text;
  final List<DestinationPlaceSuggestion> places;
}

extension on _ChatRole {
  String get value => switch (this) {
        _ChatRole.user => 'user',
        _ChatRole.assistant => 'assistant',
        _ChatRole.system => 'system',
      };
}
