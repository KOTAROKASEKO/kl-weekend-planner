import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_destination_links.dart';
import '../models/destination_place_suggestion.dart';
import '../models/past_trip.dart' show PastTrip;
import '../services/chat_destination_callable.dart';
import '../models/transport_mode.dart';
import '../widgets/destination_place_carousel.dart';

/// Cloud Functions `onCall` returns `{ data: { text: "..." } }`; the client
/// receives `data` as [HttpsCallableResult.data] — shape can vary by platform.
String _textFromCallableData(dynamic data) {
  if (data == null) return '';
  if (data is String) return data.trim();
  if (data is Map) {
    final map = Map<Object?, Object?>.from(data);
    final text = map['text'];
    if (text != null) return text.toString().trim();
  }
  return data.toString().trim();
}

String _tripAdviceTextFromCallableData(dynamic data) {
  if (data == null) return '';
  if (data is String) return data.trim();
  if (data is Map) {
    final map = Map<Object?, Object?>.from(data);
    final text = map['text'];
    if (text != null) return text.toString().trim();
  }
  return '';
}

List<String> _parseDestinationLines(String text) {
  var lines = text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .map(
        (line) => line
            .replaceFirst(RegExp(r'^[\-\*\d\.\)\s]+'), '')
            .trim(),
      )
      .where((line) => line.isNotEmpty)
      .toList();

  // Single line with commas (common when the model ignores "one per line")
  if (lines.length == 1) {
    final only = lines.first;
    if (only.contains(',')) {
      lines = only
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .map(
            (line) => line
                .replaceFirst(RegExp(r'^[\-\*\d\.\)\s]+'), '')
                .trim(),
          )
          .where((line) => line.isNotEmpty)
          .toList();
    }
  }

  return lines.toSet().toList();
}

String _suggestionHeaderFromCallable(dynamic data) {
  if (data is! Map) return 'place';
  final raw = data['header']?.toString().trim().toLowerCase();
  return raw == 'activity' ? 'activity' : 'place';
}

class _ActivitySuggestion {
  const _ActivitySuggestion({
    required this.name,
    required this.description,
    this.bestFor,
    this.locationHint,
  });

  final String name;
  final String description;
  final String? bestFor;
  final String? locationHint;
}

List<_ActivitySuggestion> _parseActivitiesFromCallable(dynamic data) {
  if (data is! Map) return const [];
  final raw = data['activities'];
  if (raw is! List) return const [];
  final out = <_ActivitySuggestion>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final map = Map<Object?, Object?>.from(item);
    final name = (map['name'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    final description = (map['description'] ?? '').toString().trim();
    final bestFor = (map['bestFor'] ?? '').toString().trim();
    final locationHint = (map['locationHint'] ?? '').toString().trim();
    out.add(
      _ActivitySuggestion(
        name: name,
        description: description,
        bestFor: bestFor.isEmpty ? null : bestFor,
        locationHint: locationHint.isEmpty ? null : locationHint,
      ),
    );
  }
  return out;
}

String _to24h(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay? _from24h(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return null;
  if (h < 0 || h > 23 || m < 0 || m > 59) return null;
  return TimeOfDay(hour: h, minute: m);
}

Uri _googleMapsSearchUri({required String query}) {
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': query,
  });
}

/// Google Maps [travelmode] for /maps/dir/
String _mapsTravelMode(TransportMode? mode) {
  return switch (mode) {
    TransportMode.grab || TransportMode.car => 'driving',
    TransportMode.train => 'transit',
    TransportMode.walk => 'walking',
    TransportMode.bicycle => 'bicycling',
    null => 'driving',
  };
}

/// Directions between two stops (uses leg transport when set).
Uri _googleMapsLegUri({
  required String fromStop,
  required String toStop,
  TransportMode? legMode,
}) {
  final o = fromStop.trim();
  final d = toStop.trim();
  if (o.isNotEmpty && d.isNotEmpty) {
    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'origin': o,
      'destination': d,
      'travelmode': _mapsTravelMode(legMode),
    });
  }
  if (d.isNotEmpty) {
    return _googleMapsSearchUri(query: d);
  }
  if (o.isNotEmpty) {
    return _googleMapsSearchUri(query: o);
  }
  return _googleMapsSearchUri(query: 'Malaysia');
}

Future<void> _launchGoogleMapsUri(Uri uri) async {
  if (!await canLaunchUrl(uri)) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

class TripTimelineScreen extends StatefulWidget {
  const TripTimelineScreen({
    super.key,
    required this.startingPoint,
    required this.mainDestination,
    this.initialStops,
    this.initialLegModes,
    this.initialLegLeaveAt24h,
    this.initialNotesByDestination,
    this.tripId,
  });

  final String startingPoint;
  final String mainDestination;
  final List<String>? initialStops;
  final List<String>? initialLegModes;
  final List<String?>? initialLegLeaveAt24h;
  final List<String>? initialNotesByDestination;
  final String? tripId;

  @override
  State<TripTimelineScreen> createState() => _TripTimelineScreenState();
}

class _TripTimelineScreenState extends State<TripTimelineScreen> {
  String? _editingTripId;
  late final List<TextEditingController> _placeControllers;
  late final List<TextEditingController> _noteControllers;
  late final List<FocusNode> _placeFocusNodes;
  late List<TransportMode?> _legModes;
  late List<TimeOfDay?> _legLeaveAt;
  final Set<int> _suggestingStops = {};
  final Set<int> _expandedNoteStops = {};
  /// Tap-to-edit on a filled place: mount TextField before focus (see [manualEditing]).
  final Set<int> _manualHeaderEditPending = {};
  bool _savingTrip = false;

  FocusNode _createPlaceFocusNode() {
    final node = FocusNode();
    node.addListener(() {
      if (!mounted) return;
      if (!node.hasFocus) {
        final i = _placeFocusNodes.indexOf(node);
        if (i >= 0) _manualHeaderEditPending.remove(i);
      }
      setState(() {});
    });
    return node;
  }

  @override
  void initState() {
    super.initState();
    _editingTripId ??=
        widget.tripId ?? DateTime.now().millisecondsSinceEpoch.toString();
    final initialStops = (widget.initialStops ?? const [])
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final stops = initialStops.length >= 2
        ? initialStops
        : [widget.startingPoint, widget.mainDestination];

    _placeControllers = stops.map((s) => TextEditingController(text: s)).toList();
    final initialNotes = widget.initialNotesByDestination ?? const <String>[];
    _noteControllers = List.generate(
      stops.length,
      (i) => TextEditingController(
        text: i < initialNotes.length ? initialNotes[i] : '',
      ),
    );
    for (var i = 0; i < _noteControllers.length; i++) {
      if (_noteControllers[i].text.trim().isNotEmpty) {
        _expandedNoteStops.add(i);
      }
    }
    _placeFocusNodes =
        List.generate(_placeControllers.length, (_) => _createPlaceFocusNode());
    _legModes = List.generate(stops.length - 1, (_) => null);
    _legLeaveAt = List.generate(stops.length - 1, (_) => null);

    final initialModes = widget.initialLegModes ?? const [];
    for (var i = 0; i < _legModes.length && i < initialModes.length; i++) {
      final modeLabel = initialModes[i];
      for (final mode in TransportMode.values) {
        if (mode.label == modeLabel) {
          _legModes[i] = mode;
          break;
        }
      }
    }

    final initialLeaveAt = widget.initialLegLeaveAt24h ?? const [];
    for (var i = 0; i < _legLeaveAt.length && i < initialLeaveAt.length; i++) {
      _legLeaveAt[i] = _from24h(initialLeaveAt[i]);
    }
  }

  String get _resolvedTripId =>
      _editingTripId ??=
          widget.tripId ?? DateTime.now().millisecondsSinceEpoch.toString();

  @override
  void dispose() {
    for (final c in _placeControllers) {
      c.dispose();
    }
    for (final c in _noteControllers) {
      c.dispose();
    }
    for (final n in _placeFocusNodes) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _pickLegLeaveAt(int legIndex) async {
    final initial = _legLeaveAt[legIndex] ?? TimeOfDay.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (!mounted || picked == null) return;
    setState(() => _legLeaveAt[legIndex] = picked);
  }

  void _syncLegLength() {
    final target = _placeControllers.length - 1;
    if (target < 0) return;
    while (_legModes.length < target) {
      _legModes.add(null);
    }
    while (_legModes.length > target) {
      _legModes.removeLast();
    }
    while (_legLeaveAt.length < target) {
      _legLeaveAt.add(null);
    }
    while (_legLeaveAt.length > target) {
      _legLeaveAt.removeLast();
    }
  }

  void _remapManualHeaderEditPending(int Function(int i) map) {
    final next = _manualHeaderEditPending.map(map).toSet();
    _manualHeaderEditPending
      ..clear()
      ..addAll(next);
  }

  void _addStop() {
    setState(() {
      _placeControllers.add(TextEditingController());
      _noteControllers.add(TextEditingController());
      _placeFocusNodes.add(_createPlaceFocusNode());
      _syncLegLength();
    });
  }

  void _insertStopAt(int index) {
    final safeIndex = index.clamp(1, _placeControllers.length);
    setState(() {
      _remapManualHeaderEditPending((i) => i >= safeIndex ? i + 1 : i);
      final nextExpanded = _expandedNoteStops
          .map((i) => i >= safeIndex ? i + 1 : i)
          .toSet();
      _expandedNoteStops
        ..clear()
        ..addAll(nextExpanded);
      _placeControllers.insert(safeIndex, TextEditingController());
      _noteControllers.insert(safeIndex, TextEditingController());
      _placeFocusNodes.insert(safeIndex, _createPlaceFocusNode());
      _syncLegLength();
    });
  }

  void _removeLastStop() {
    if (_placeControllers.length <= 2) return;
    setState(() {
      _manualHeaderEditPending.remove(_placeControllers.length - 1);
      _expandedNoteStops.remove(_placeControllers.length - 1);
      _placeControllers.removeLast().dispose();
      _noteControllers.removeLast().dispose();
      _placeFocusNodes.removeLast().dispose();
      _syncLegLength();
    });
  }

  Future<bool> _confirmRemoveStop(int stopIndex) async {
    final placeName = _placeControllers[stopIndex].text.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove destination?'),
        content: Text(
          placeName.isEmpty
              ? 'This destination card will be removed.'
              : '"$placeName" will be removed from this timeline.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _setLegMode(int legIndex, TransportMode mode) {
    setState(() {
      _legModes[legIndex] = mode;
    });
  }

  /// Opens Google Maps directions for the leg from [legIndex] → [legIndex + 1].
  void _openLegInMaps(int legIndex) {
    if (legIndex < 0 || legIndex + 1 >= _placeControllers.length) return;
    final from = _placeControllers[legIndex].text.trim();
    final to = _placeControllers[legIndex + 1].text.trim();
    final legMode = legIndex < _legModes.length ? _legModes[legIndex] : null;
    unawaited(
      _launchGoogleMapsUri(
        _googleMapsLegUri(fromStop: from, toStop: to, legMode: legMode),
      ),
    );
  }

  /// Calls deployed [chatDestinationAssistant] and returns summary + suggestion cards.
  Future<
      ({
        String fullText,
        String header,
        List<DestinationPlaceSuggestion> places,
        List<_ActivitySuggestion> activities,
      })>
      _fetchAiSuggestions(
    int stopIndex, {
    String consultation = '',
  }) async {
    final previousDestination = stopIndex > 0
        ? _placeControllers[stopIndex - 1].text.trim()
        : widget.startingPoint.trim();
    final transportMode = stopIndex > 0
        ? _legModes[stopIndex - 1]?.label
        : null;
    final current = _placeControllers[stopIndex].text.trim();
    final knownStops = _placeControllers
        .map((c) => c.text.trim())
        .where((p) => p.isNotEmpty)
        .join(', ');

    // Callable requires non-empty prompt (see functions/index.js).
    final prompt = current.isNotEmpty
        ? current
        : 'Suggest next destination options for my trip.';

    final result = await callChatDestinationAssistant({
      'prompt': prompt,
      'currentLocation': previousDestination,
      'previousDestination': previousDestination,
      'transportMode': transportMode,
      'userPreference': consultation.trim(),
      'knownStops': knownStops,
      'requestType': 'destination_suggestions',
      'history': const [],
    });

    final text = _textFromCallableData(result.data);
    final header = _suggestionHeaderFromCallable(result.data);
    var places = parseDestinationPlacesFromCallable(result.data);
    final activities = _parseActivitiesFromCallable(result.data);
    if (header == 'place' && places.isEmpty && text.isNotEmpty) {
      places = _parseDestinationLines(text)
          .map(
            (name) => DestinationPlaceSuggestion(
              name: name,
              description: '',
              routeFromPrevious: '',
            ),
          )
          .toList();
    }
    if (text.isEmpty && places.isEmpty && activities.isEmpty) {
      throw StateError('Empty response from chatDestinationAssistant');
    }

    return (
      fullText: text,
      header: header,
      places: places,
      activities: activities,
    );
  }

  Future<DestinationPlaceSuggestion?> _showAiConsultationSheet(int stopIndex) {
    return showModalBottomSheet<DestinationPlaceSuggestion>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.92,
      ),
      builder: (context) {
        return _AiConsultationSheet(
          onConsult: (consultation) => _fetchAiSuggestions(
            stopIndex,
            consultation: consultation,
          ),
        );
      },
    );
  }

  Future<void> _pickAiDestination(int stopIndex) async {
    if (_suggestingStops.contains(stopIndex)) return;
    setState(() => _suggestingStops.add(stopIndex));

    try {
      final selected = await _showAiConsultationSheet(stopIndex);
      if (!mounted || selected == null) return;
      setState(() {
        _placeControllers[stopIndex].text = selected.name;
        final autoNote = _autoNoteFromAiSuggestion(selected);
        if (autoNote.isNotEmpty) {
          final existing = _noteControllers[stopIndex].text.trim();
          _noteControllers[stopIndex].text = existing.isEmpty
              ? autoNote
              : '$existing\n\n$autoNote';
          _expandedNoteStops.add(stopIndex);
        }
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('AI suggestions failed. Please try again.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _suggestingStops.remove(stopIndex));
      }
    }
  }

  String _autoNoteFromAiSuggestion(DestinationPlaceSuggestion place) {
    final lines = <String>[];
    lines.add('AI suggestion: ${place.name}');
    if (place.description.trim().isNotEmpty) {
      lines.add('');
      lines.add(place.description.trim());
    }
    if (place.routeFromPrevious.trim().isNotEmpty) {
      lines.add('');
      lines.add('Route from previous:');
      lines.add(place.routeFromPrevious.trim());
    }
    if (place.transportTags.isNotEmpty) {
      lines.add('');
      lines.add('Transport tags: ${place.transportTags.join(' / ')}');
    }
    if (place.availableTransportation.isNotEmpty) {
      lines.add('Available transportation: ${place.availableTransportation.join(', ')}');
    }
    if (place.formattedAddress != null && place.formattedAddress!.trim().isNotEmpty) {
      lines.add('');
      lines.add('Address: ${place.formattedAddress!.trim()}');
    }
    if (place.rating != null) {
      final ratingText = place.userRatingsTotal != null
          ? '${place.rating!.toStringAsFixed(1)} (${place.userRatingsTotal})'
          : place.rating!.toStringAsFixed(1);
      lines.add('Rating: $ratingText');
    }
    if (place.googleMapsUri != null && place.googleMapsUri!.trim().isNotEmpty) {
      lines.add('');
      lines.add('Map: ${place.googleMapsUri!.trim()}');
    }
    if (place.reviews.isNotEmpty) {
      lines.add('');
      lines.add('Top reviews:');
      for (final review in place.reviews.take(2)) {
        final who = review.author.trim().isEmpty ? 'Reviewer' : review.author.trim();
        final text = review.text.trim();
        if (text.isEmpty) continue;
        lines.add('- $who: $text');
      }
    }
    return lines.join('\n').trim();
  }

  /// Card per **Destination N** (place + note + leave/transport from this stop) → connector → …
  List<Widget> _buildTimelineChildren(ThemeData theme, ColorScheme colorScheme) {
    final n = _placeControllers.length;
    final out = <Widget>[];

    for (var i = 0; i < n; i++) {
      out.add(_destinationSegment(i, theme, colorScheme));
      if (i < n - 1) {
        out.add(
          _LegConnector(
            colorScheme: colorScheme,
            onAddPressed: () => _insertStopAt(i + 1),
            previousStopName: _placeControllers[i].text.trim(),
            nextStopName: _placeControllers[i + 1].text.trim(),
            onOpenMaps: () => _openLegInMaps(i),
          ),
        );
      }
    }

    out.add(
      _LegConnector(
        colorScheme: colorScheme,
        onAddPressed: _addStop,
        previousStopName: '',
        nextStopName: '',
      ),
    );

    if (_placeControllers.length > 2) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Center(
            child: TextButton.icon(
              onPressed: _removeLastStop,
              icon: const Icon(Icons.remove_circle_outline, size: 20),
              label: const Text('Remove last stop'),
            ),
          ),
        ),
      );
    }

    return out;
  }

  String _destinationHeaderTitle(int stopIndex) {
    final n = stopIndex + 1;
    final text = _placeControllers[stopIndex].text.trim();
    final focused = _placeFocusNodes[stopIndex].hasFocus;
    if (focused) return 'Destination $n';
    if (text.isNotEmpty) return text;
    return 'Destination $n';
  }

  void _onDestinationHeaderOrPlaceTap(int stopIndex) {
    final text = _placeControllers[stopIndex].text.trim();
    if (text.isEmpty || _placeFocusNodes[stopIndex].hasFocus) return;
    setState(() {
      _manualHeaderEditPending.add(stopIndex);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _placeFocusNodes[stopIndex].requestFocus();
    });
  }

  String _destinationHeaderSubtitle(int stopIndex) {
    final n = stopIndex + 1;
    final text = _placeControllers[stopIndex].text.trim();
    final focused = _placeFocusNodes[stopIndex].hasFocus;
    if (!focused && text.isNotEmpty) {
      return 'Stop $n · tap title to edit';
    }
    return stopIndex < _placeControllers.length - 1
        ? 'Place, note, then how you leave toward the next stop'
        : 'Place & note (final stop)';
  }

  Widget _manualPlaceHeaderBody(
    int stopIndex,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final text = _placeControllers[stopIndex].text.trim();
    final focused = _placeFocusNodes[stopIndex].hasFocus;
    final editing =
        text.isEmpty || focused || _manualHeaderEditPending.contains(stopIndex);

    if (editing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _placeControllers[stopIndex],
            focusNode: _placeFocusNodes[stopIndex],
            textCapitalization: TextCapitalization.none,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Place name',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              filled: true,
              fillColor: colorScheme.surface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _destinationHeaderSubtitle(stopIndex),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _destinationHeaderTitle(stopIndex),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          _destinationHeaderSubtitle(stopIndex),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _destinationSegment(int stopIndex, ThemeData theme, ColorScheme colorScheme) {
    final n = stopIndex + 1;
    final showAiButton = stopIndex > 0;
    final canRemoveThisStop = stopIndex > 0 && _placeControllers.length > 2;
    final placeText = _placeControllers[stopIndex].text.trim();
    final placeFocused = _placeFocusNodes[stopIndex].hasFocus;
    final manualEditing = placeText.isEmpty ||
        placeFocused ||
        _manualHeaderEditPending.contains(stopIndex);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (manualEditing) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: colorScheme.primaryContainer,
                        foregroundColor: colorScheme.onPrimaryContainer,
                        child: Text(
                          '$n',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _manualPlaceHeaderBody(
                        stopIndex,
                        theme,
                        colorScheme,
                      ),
                    ),
                  ],
                  if (!manualEditing)
                    Expanded(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _onDestinationHeaderOrPlaceTap(stopIndex),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 4,
                              horizontal: 4,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: CircleAvatar(
                                    radius: 16,
                                    backgroundColor:
                                        colorScheme.primaryContainer,
                                    foregroundColor:
                                        colorScheme.onPrimaryContainer,
                                    child: Text(
                                      '$n',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _manualPlaceHeaderBody(
                                    stopIndex,
                                    theme,
                                    colorScheme,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (showAiButton)
                    IconButton(
                      tooltip: 'AI suggestions',
                      onPressed: _suggestingStops.contains(stopIndex)
                          ? null
                          : () => _pickAiDestination(stopIndex),
                      icon: _suggestingStops.contains(stopIndex)
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_outlined),
                    ),
                  IconButton(
                    tooltip: canRemoveThisStop
                        ? 'Remove this destination'
                        : 'At least 2 destinations are required',
                    onPressed: canRemoveThisStop
                        ? () async {
                            final confirmed =
                                await _confirmRemoveStop(stopIndex);
                            if (!confirmed || !mounted) return;
                            setState(() {
                              _manualHeaderEditPending.remove(stopIndex);
                              _remapManualHeaderEditPending(
                                (i) => i > stopIndex ? i - 1 : i,
                              );
                              final nextExpanded = _expandedNoteStops
                                  .where((i) => i != stopIndex)
                                  .map((i) => i > stopIndex ? i - 1 : i)
                                  .toSet();
                              _expandedNoteStops
                                ..clear()
                                ..addAll(nextExpanded);
                              _placeControllers.removeAt(stopIndex).dispose();
                              _noteControllers.removeAt(stopIndex).dispose();
                              _placeFocusNodes.removeAt(stopIndex).dispose();
                              _syncLegLength();
                            });
                          }
                        : null,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _TripNoteField(
                destinationNumber: n,
                controller: _noteControllers[stopIndex],
                expanded: _expandedNoteStops.contains(stopIndex),
                onToggle: () {
                  setState(() {
                    if (_expandedNoteStops.contains(stopIndex)) {
                      _expandedNoteStops.remove(stopIndex);
                    } else {
                      _expandedNoteStops.add(stopIndex);
                    }
                  });
                },
              ),
              if (stopIndex < _placeControllers.length - 1) ...[
                const SizedBox(height: 16),
                Divider(height: 1, color: colorScheme.outlineVariant),
                const SizedBox(height: 12),
                Text(
                  'Leaving this stop',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Applies to travel from here to the next destination.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                _LegTransportPicker(
                  leaveAt: _legLeaveAt[stopIndex],
                  onPickLeaveTime: () => _pickLegLeaveAt(stopIndex),
                  selected: _legModes[stopIndex],
                  onSelect: (m) => _setLegMode(stopIndex, m),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Map<String, dynamic> _tripToFirestoreMap(PastTrip trip) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return {
      'title': trip.title,
      'subtitle': trip.subtitle,
      ...?uid != null ? {'uid': uid} : null,
      'createdAt': trip.createdAt == null
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(trip.createdAt!),
      'leaveAtLabel': trip.leaveAtLabel,
      'stops': trip.stops,
      'legModes': trip.legModes,
      'legLeaveAt24h': trip.legLeaveAt24h,
      'notesByDestination': trip.notesByDestination,
      'checklistByDestination': trip.checklistByDestination
          ?.map(
            (rows) => rows
                .map(
                  (row) => {
                    'text': row.text,
                    'done': row.done,
                  },
                )
                .toList(),
          )
          .toList(),
    };
  }

  Future<void> _saveTripToFirestore(PastTrip trip) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) {
      throw StateError('Sign in required to save trip.');
    }
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('trips')
        .doc(trip.id)
        .set(_tripToFirestoreMap(trip), SetOptions(merge: true));
  }

  PastTrip? _buildTripForPersist() {
    final places = _placeControllers.map((c) => c.text.trim()).toList();
    if (places.any((p) => p.isEmpty)) return null;

    final title = places.length >= 2
        ? '${places.first} → ${places.last}'
        : places.first;
    final legSummary = _legModes.asMap().entries.map((e) {
      final m = e.value;
      if (m == null) return '…';
      return m.label;
    }).join(' · ');
    final subtitle =
        '${places.length} stop${places.length == 1 ? '' : 's'}${legSummary.isNotEmpty ? ' · $legSummary' : ''}';

    final leaveJoined = _legLeaveAt
        .whereType<TimeOfDay>()
        .map((t) => t.format(context))
        .join(' · ');
    final leaveAtLabel = leaveJoined.isEmpty ? null : leaveJoined;

    final notesByDestination = _noteControllers
        .map((c) => c.text.trim())
        .toList(growable: false);

    return PastTrip(
      id: _resolvedTripId,
      title: title,
      subtitle: subtitle,
      createdAt: DateTime.now(),
      leaveAtLabel: leaveAtLabel,
      checklistByDestination: null,
      notesByDestination: notesByDestination,
      stops: places,
      legModes: _legModes.map((m) => m?.label ?? '').toList(),
      legLeaveAt24h: _legLeaveAt.map((t) => t == null ? null : _to24h(t)).toList(),
    );
  }

  Future<void> _shareTrip() async {
    if (_savingTrip) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in required to share this trip.')),
      );
      return;
    }
    final trip = _buildTripForPersist();
    if (trip == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fill in every stop before sharing.')),
      );
      return;
    }
    setState(() => _savingTrip = true);
    try {
      await _saveTripToFirestore(trip);
      final link = shareTripDeepLink(uid: uid, tripId: trip.id);
      final text = StringBuffer()
        ..writeln('My trip plan: ${trip.title}')
        ..writeln()
        ..writeln('Stops: ${(trip.stops ?? const []).join(' -> ')}')
        ..writeln()
        ..write(link);
      await Share.share(text.toString(), subject: trip.title);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share trip: $e')),
      );
    } finally {
      if (mounted) setState(() => _savingTrip = false);
    }
  }

  Future<String> _fetchTripSaveAdvice({
    required List<String> stops,
    required List<String> transportModes,
  }) async {
    final result = await callTripSaveAdviceAssistant({
      'stops': stops,
      'transportModes': transportModes,
    });
    final text = _tripAdviceTextFromCallableData(result.data);
    if (text.isEmpty) {
      throw StateError('Empty response from generateTripSaveAdvice');
    }
    return text;
  }

  Future<void> _showTripAdviceDialog(String markdown) {
    return showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('持ち物・注意点'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: MarkdownBody(
                data: markdown,
                // Avoid rare semantics assertion loops in dialog rendering.
                selectable: false,
                shrinkWrap: true,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _finish() async {
    if (_savingTrip) return;
    final trip = _buildTripForPersist();
    if (trip == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fill in every stop or remove empty rows.')),
      );
      return;
    }

    setState(() => _savingTrip = true);

    if (!mounted) {
      setState(() => _savingTrip = false);
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: Center(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 20),
                    Text(
                      'Saving trip…',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Firestore save and AI memo run together.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    try {
      final transportModes = _legModes
          .whereType<TransportMode>()
          .map((mode) => mode.label)
          .toList();
      final places = _placeControllers.map((c) => c.text.trim()).toList();

      final saveFuture = _saveTripToFirestore(trip);
      final adviceFuture = _fetchTripSaveAdvice(
        stops: places,
        transportModes: transportModes,
      ).catchError((Object e, StackTrace st) => '');

      await saveFuture;
      final advice = await adviceFuture;

      if (!mounted) return;
      Navigator.of(context).pop();

      if (advice.isNotEmpty) {
        await _showTripAdviceDialog(advice);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Saved. AI travel memo is unavailable now, please try again later.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to save trip to Firestore. Please try again.'),
          ),
        );
      }
      return;
    } finally {
      if (mounted) {
        setState(() => _savingTrip = false);
      }
    }

    if (!mounted) return;
    Navigator.of(context).pop(trip);
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.mainDestination.trim().isEmpty
              ? 'Your route'
              : widget.mainDestination.trim(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: colorScheme.inversePrimary,
        actions: [
          if (_savingTrip)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else ...[
            IconButton(
              tooltip: 'Save',
              onPressed: _finish,
              icon: const Icon(Icons.save_outlined),
            ),
            IconButton(
              tooltip: 'Share',
              onPressed: _shareTrip,
              icon: const Icon(Icons.share_outlined),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            ..._buildTimelineChildren(theme, colorScheme),
          ],
        ),
      ),
    );
  }
}

class _AiConsultationSheet extends StatefulWidget {
  const _AiConsultationSheet({
    required this.onConsult,
  });

  final Future<
      ({
        String fullText,
        String header,
        List<DestinationPlaceSuggestion> places,
        List<_ActivitySuggestion> activities,
      })> Function(
    String consultation,
  ) onConsult;

  @override
  State<_AiConsultationSheet> createState() => _AiConsultationSheetState();
}

class _AiConsultationSheetState extends State<_AiConsultationSheet> {
  final TextEditingController _consultationController = TextEditingController();
  final List<DestinationPlaceSuggestion> _places = [];
  final List<_ActivitySuggestion> _activities = [];
  String _header = 'place';
  String? _fullAnswerText;
  bool _loading = false;
  bool _suggestionsFetched = false;
  String? _errorText;

  @override
  void dispose() {
    _consultationController.dispose();
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    if (_loading || _suggestionsFetched) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final result = await widget.onConsult(_consultationController.text);
      if (!mounted) return;
      setState(() {
        _fullAnswerText = result.fullText;
        _header = result.header;
        _places
          ..clear()
          ..addAll(result.places);
        _activities
          ..clear()
          ..addAll(result.activities);
        _suggestionsFetched = true;
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      debugPrint('chatDestinationAssistant: ${e.code} ${e.message}');
      setState(() {
        _errorText = e.code == 'unauthenticated'
            ? 'Could not reach the AI function (Cloud Run IAM). Grant Invoker '
                'to allUsers on the asia-northeast1 callable service, or '
                'redeploy functions. See functions/CLOUD_RUN_IAM.md.'
            : e.message?.trim().isNotEmpty == true
                ? e.message!
                : '${e.code}: Cloud Function failed. Deploy chatDestinationAssistant or check region (see firebase_functions_config.dart).';
      });
    } on TimeoutException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = e.message ?? 'Request timed out.';
      });
    } catch (e, st) {
      if (!mounted) return;
      debugPrint('chatDestinationAssistant error: $e\n$st');
      setState(() {
        _errorText = 'Could not fetch suggestions: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AI consultation',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _consultationController,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText:
                      'i want a quiet cafe, or very popular club, somewhere i can experience tradition.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: (_loading || _suggestionsFetched)
                    ? null
                    : _loadSuggestions,
                icon: _loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_outlined),
                label: Text(
                  _loading
                      ? 'Consulting...'
                      : _suggestionsFetched
                          ? 'Suggestions loaded'
                          : 'Get suggestions',
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: TextStyle(color: colorScheme.error),
                ),
              ],
              if (_fullAnswerText != null &&
                  _fullAnswerText!.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Answer',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: MarkdownBody(
                      data: _fullAnswerText!,
                      selectable: true,
                      shrinkWrap: true,
                    ),
                  ),
                ),
              ],
              if (_header == 'place' && _places.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Swipe cards · tap to set destination',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                DestinationPlaceCarousel(
                  places: _places,
                  onPlaceTap: (place) =>
                      Navigator.of(context).pop<DestinationPlaceSuggestion>(place),
                ),
              ] else if (_header == 'activity' && _activities.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Activities',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                _ActivitySuggestionList(activities: _activities),
              ] else if ((_fullAnswerText ?? '').trim().isNotEmpty &&
                  !_loading) ...[
                const SizedBox(height: 8),
                Text(
                  _header == 'activity'
                      ? 'No activity cards returned.'
                      : 'No place cards returned — use the answer above and type the place manually.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivitySuggestionList extends StatelessWidget {
  const _ActivitySuggestionList({required this.activities});

  final List<_ActivitySuggestion> activities;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: activities
          .map(
            (a) => Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.name,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  if (a.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      a.description,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                  if (a.bestFor != null && a.bestFor!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Best for: ${a.bestFor!}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (a.locationHint != null && a.locationHint!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Where: ${a.locationHint!}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          )
          .toList(growable: false),
    );
  }
}

class _LegConnector extends StatelessWidget {
  const _LegConnector({
    required this.colorScheme,
    required this.onAddPressed,
    required this.previousStopName,
    required this.nextStopName,
    this.onOpenMaps,
  });

  final ColorScheme colorScheme;
  final VoidCallback onAddPressed;
  /// Stops above / below this connector (for showing the route chip).
  final String previousStopName;
  final String nextStopName;
  final VoidCallback? onOpenMaps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canMaps = onOpenMaps != null &&
        (previousStopName.trim().isNotEmpty ||
            nextStopName.trim().isNotEmpty);
    const stackH = 42.0;
    const fab = 24.0;

    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8, top: 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final cx = w / 2;
          return SizedBox(
            height: stackH,
            width: w,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: cx - 1.5,
                  top: 0,
                  child: Container(
                    width: 3,
                    height: stackH,
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                Positioned(
                  left: cx - fab / 2,
                  top: (stackH - fab) / 2,
                  width: fab,
                  height: fab,
                  child: FloatingActionButton.small(
                    heroTag: null,
                    onPressed: onAddPressed,
                    elevation: 0,
                    child: const Icon(Icons.add, size: 16),
                  ),
                ),
                if (canMaps)
                  Positioned(
                    left: cx + fab / 2 + 10,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: onOpenMaps,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.directions_outlined,
                                  size: 18,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'route',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TripNoteField extends StatelessWidget {
  const _TripNoteField({
    required this.destinationNumber,
    required this.controller,
    required this.expanded,
    required this.onToggle,
  });

  final int destinationNumber;
  final TextEditingController controller;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: colorScheme.surface.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      Icons.sticky_note_2_outlined,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Note · Destination $destinationNumber',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded) ...[
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                minLines: 3,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Write anything...',
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ] else if (controller.text.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                controller.text.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegTransportPicker extends StatelessWidget {
  const _LegTransportPicker({
    required this.leaveAt,
    required this.onPickLeaveTime,
    required this.selected,
    required this.onSelect,
  });

  final TimeOfDay? leaveAt;
  final VoidCallback onPickLeaveTime;
  final TransportMode? selected;
  final ValueChanged<TransportMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: onPickLeaveTime,
              icon: const Icon(Icons.alarm_outlined),
              tooltip: leaveAt?.format(context) ?? 'Departure time',
            ),
            const SizedBox(width: 2),
            Text(
              'Leave at',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (leaveAt != null) ...[
              const SizedBox(width: 8),
              Text(
                leaveAt!.format(context),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: colorScheme.primary,
                ),
              ),
            ],
            const Spacer(),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: TransportMode.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final mode = TransportMode.values[index];
              final isSelected = selected == mode;
              return ChoiceChip(
                label: Text(mode.label),
                avatar: Icon(
                  mode.icon,
                  size: 18,
                  color: isSelected
                      ? colorScheme.onSecondaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                selected: isSelected,
                onSelected: (_) => onSelect(mode),
                showCheckmark: false,
              );
            },
          ),
        ),
      ],
    );
  }
}

