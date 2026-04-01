import 'dart:async';

import 'package:algoliasearch/algoliasearch_lite.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_destination_links.dart';
import '../config/algolia_config.dart';
import '../models/destination_place_suggestion.dart';
import '../services/algolia_destinations_search.dart';
import '../models/past_trip.dart';
import '../widgets/destination_place_carousel.dart';
import '../widgets/network_image_blurred_frame.dart';
import 'trip_timeline_screen.dart';

String? _googleMapsSearchUrlFromCoords(double? lat, double? lng) {
  if (lat == null || lng == null) return null;
  if (lat.abs() <= 1e-6 && lng.abs() <= 1e-6) return null;
  return 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
}

bool _isFirebaseDynamicLinkUri(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return false;
  final host = uri.host.toLowerCase();
  if (host.endsWith('.page.link')) return true;
  if (host == 'goo.gl' || host == 'app.goo.gl') return true;
  if (host.endsWith('.app.goo.gl')) return true;
  return false;
}

/// Prefer lat/lng Maps URLs; skip deprecated Firebase Dynamic Links when coords exist.
String? _preferredMapsUrl({
  required double? lat,
  required double? lng,
  required String? googleMapsUrl,
}) {
  final fromCoords = _googleMapsSearchUrlFromCoords(lat, lng);
  if (fromCoords != null) return fromCoords;
  final trimmed = googleMapsUrl?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  if (_isFirebaseDynamicLinkUri(trimmed)) return null;
  return trimmed;
}

class WhereYouTravelScreen extends StatefulWidget {
  const WhereYouTravelScreen({
    super.key,
    this.initialDestinationObjectId,
  });

  /// If set, loads this Algolia destination and shows the detail sheet (e.g. app link).
  final String? initialDestinationObjectId;

  @override
  State<WhereYouTravelScreen> createState() => _WhereYouTravelScreenState();
}

class _WhereYouTravelScreenState extends State<WhereYouTravelScreen> {
  final _fromController = TextEditingController(text: 'home');
  final _toController = TextEditingController();
  final _algoliaSearchController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  Timer? _algoliaDebounce;
  List<Hit> _algoliaHits = [];
  bool _algoliaLoading = false;
  String? _algoliaError;
  bool _algoliaInitialFetchScheduled = false;

  /// When true (chip on), show all matching destinations.
  /// When false, only places reachable by Grab and/or public transport
  /// (Algolia facets or transportTags).
  bool _iHaveACar = true;

  @override
  void initState() {
    super.initState();
    if (algoliaSearchConfigured) {
      _algoliaLoading = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_algoliaInitialFetchScheduled && algoliaSearchConfigured) {
        _algoliaInitialFetchScheduled = true;
        unawaited(_runAlgoliaSearch(''));
      }
      final id = widget.initialDestinationObjectId?.trim();
      if (id != null && id.isNotEmpty) {
        unawaited(_openDestinationFromSharedLink(id));
      }
    });
  }

  @override
  void dispose() {
    _algoliaDebounce?.cancel();
    _fromController.dispose();
    _toController.dispose();
    _algoliaSearchController.dispose();
    AlgoliaDestinationsSearch.disposeClient();
    super.dispose();
  }

  void _scheduleAlgoliaSearch() {
    _algoliaDebounce?.cancel();
    if (!algoliaSearchConfigured) return;
    _algoliaDebounce = Timer(const Duration(milliseconds: 360), () {
      if (!mounted) return;
      _runAlgoliaSearch(_algoliaSearchController.text);
    });
  }

  Future<void> _runAlgoliaSearch(String query) async {
    if (!algoliaSearchConfigured) return;
    setState(() {
      _algoliaLoading = true;
      _algoliaError = null;
    });
    try {
      final res = await AlgoliaDestinationsSearch.searchDestinations(
        query,
        requireNonCarOnlyAccess: !_iHaveACar,
      );
      if (!mounted) return;
      setState(() {
        _algoliaLoading = false;
        _algoliaHits = res?.hits ?? [];
      });
    } catch (e, st) {
      debugPrint('Algolia search failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _algoliaLoading = false;
        _algoliaError = e.toString();
        _algoliaHits = [];
      });
    }
  }

  Future<void> _openDestinationFromSharedLink(String objectId) async {
    if (!algoliaSearchConfigured) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Search is not configured.')),
      );
      return;
    }
    try {
      final hit =
          await AlgoliaDestinationsSearch.getDestinationByObjectId(objectId);
      if (!mounted) return;
      if (hit == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('この場所は見つかりませんでした。')),
        );
        return;
      }
      await _showAlgoliaDestinationSheet(hit);
    } catch (e, st) {
      debugPrint('Open shared destination failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('開けませんでした: $e')),
      );
    }
  }

  String _shareTextForAlgoliaDestination(
    DestinationPlaceSuggestion place,
    String objectId,
  ) {
    final buf = StringBuffer(place.name);
    if (place.description.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln();
      buf.write(place.description.trim());
    }
    if (place.transportTags.isNotEmpty) {
      buf.writeln();
      buf.writeln();
      buf.write(place.transportTags.join(' · '));
    }
    if (place.availableTransportation.isNotEmpty) {
      buf.writeln();
      buf.writeln();
      buf.write('使える交通手段: ${place.availableTransportation.join(', ')}');
    }
    buf.writeln();
    buf.writeln();
    buf.write(shareDestinationDeepLink(objectId));
    buf.writeln();
    buf.write('上のリンクをタップ（ブラウザが開いたら「Open in app」）');
    return buf.toString();
  }

  Future<void> _shareAlgoliaDestination(
    Hit hit,
    DestinationPlaceSuggestion place,
    ({double? lat, double? lng, String? googleMapsUrl}) geo,
  ) async {
    try {
      final text = _shareTextForAlgoliaDestination(place, hit.objectID);
      await Share.share(
        text,
        subject: place.name,
      );
    } catch (e, st) {
      debugPrint('Share failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('共有できませんでした: $e')),
      );
    }
  }

  Future<void> _showAlgoliaDestinationSheet(Hit hit) async {
    final place = destinationSuggestionFromAlgoliaHit(hit);
    if (place == null || !mounted) return;
    final geo = geoFromAlgoliaHit(hit);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final hasMap = geo.lat != null &&
            geo.lng != null &&
            (geo.lat!.abs() > 1e-6 || geo.lng!.abs() > 1e-6);
        final mapsUrl = _preferredMapsUrl(
          lat: geo.lat,
          lng: geo.lng,
          googleMapsUrl: geo.googleMapsUrl,
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (place.photoUrl != null &&
                      place.photoUrl!.trim().isNotEmpty)
                    SizedBox(
                      width: double.infinity,
                      child: NetworkImageBlurredFrame(
                        imageUrl: place.photoUrl!,
                        height: 180,
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          place.name,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: '共有',
                        onPressed: () => _shareAlgoliaDestination(hit, place, geo),
                        icon: const Icon(Icons.share_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (place.description.trim().isNotEmpty)
                    Text(
                      place.description,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  if (place.transportTags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: place.transportTags
                          .map((t) => _infoChip(t))
                          .toList(),
                    ),
                  ],
                  if (place.availableTransportation.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _sectionTitle(context, '使える交通手段'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: place.availableTransportation
                          .map((t) => _infoChip(t))
                          .toList(),
                    ),
                  ],
                  if (hasMap) ...[
                    const SizedBox(height: 14),
                    _sectionTitle(context, 'Map'),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 170,
                        width: double.infinity,
                        child: GoogleMap(
                          initialCameraPosition: CameraPosition(
                            target: LatLng(geo.lat!, geo.lng!),
                            zoom: 13,
                          ),
                          markers: {
                            Marker(
                              markerId: MarkerId(hit.objectID),
                              position: LatLng(geo.lat!, geo.lng!),
                              infoWindow: InfoWindow(title: place.name),
                            ),
                          },
                          myLocationEnabled: false,
                          myLocationButtonEnabled: false,
                          zoomControlsEnabled: true,
                          zoomGesturesEnabled: true,
                          mapToolbarEnabled: false,
                        ),
                      ),
                    ),
                  ],
                  if (mapsUrl != null) ...[
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => _openInMapApp(mapsUrl),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open in Maps'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.of(context).pop();
                      if (!mounted) return;
                      setState(() {
                        _toController.text = place.name;
                      });
                      if (!(_formKey.currentState?.validate() ?? false)) return;
                      await _pushTimeline();
                    },
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Use this destination'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Required';
    }
    return null;
  }

  Future<void> _pushTimeline() async {
    final from = _fromController.text.trim();
    final to = _toController.text.trim();

    final PastTrip? saved = await Navigator.of(context).push<PastTrip>(
      MaterialPageRoute(
        builder: (context) => TripTimelineScreen(
          startingPoint: from,
          mainDestination: to,
        ),
      ),
    );

    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop(saved);
    }
  }

  Future<void> _continue() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await _pushTimeline();
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
    );
  }

  Widget _infoChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge,
      ),
    );
  }

  Future<void> _openInMapApp(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open maps app.')),
        );
      }
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Map app plugin not ready. Please restart the app.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Where you travel'),
        backgroundColor: colorScheme.inversePrimary,
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Set your start and main destination. You can add more stops and legs on the next screen.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _fromController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Starting from',
                  hintText: 'City or address',
                  border: OutlineInputBorder(),
                ),
                validator: _required,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _toController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Traveling to',
                  hintText: 'Main destination',
                  border: OutlineInputBorder(),
                ),
                validator: _required,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _continue(),
              ),
              const SizedBox(height: 24),
              Material(
                color: colorScheme.surfaceContainerHigh,
                elevation: 0,
                shadowColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '⛳️Search destinations',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '🔎Search keyword',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 8),
                      if (!algoliaSearchConfigured)
                        Text(
                          'Set Application ID in lib/config/algolia_config.dart '
                          '(kAlgoliaApplicationIdEditable), or use '
                          '--dart-define=ALGOLIA_APPLICATION_ID=…',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colorScheme.error,
                              ),
                        )
                      else
                        TextField(
                          controller: _algoliaSearchController,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: 'Nature, beach, weekend…',
                            filled: true,
                            fillColor: colorScheme.surface,
                            border: const OutlineInputBorder(),
                            prefixIcon: _algoliaLoading
                                ? Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                  )
                                : const Icon(Icons.search),
                            suffixIcon:
                                _algoliaSearchController.text.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Clear',
                                        onPressed: () {
                                          setState(() {
                                            _algoliaSearchController.clear();
                                          });
                                          _runAlgoliaSearch('');
                                        },
                                        icon: const Icon(Icons.clear),
                                      )
                                    : null,
                          ),
                          onChanged: (_) {
                            setState(() {});
                            _scheduleAlgoliaSearch();
                          },
                        ),
                      if (_algoliaError != null && algoliaSearchConfigured) ...[
                        const SizedBox(height: 8),
                        Text(
                          _algoliaError!,
                          style: TextStyle(
                            color: colorScheme.error,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      
                      FilterChip(
                        avatar: Icon(
                          Icons.directions_car_outlined,
                          size: 20,
                          color: _iHaveACar
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurfaceVariant,
                        ),
                        label: const Text('I have a car'),
                        selected: _iHaveACar,
                        onSelected: (selected) {
                          setState(() => _iHaveACar = selected);
                          _scheduleAlgoliaSearch();
                        },
                        showCheckmark: false,
                        side: BorderSide(color: colorScheme.outlineVariant),
                      ),
                    ],
                  ),
                ),
              ),
              if (algoliaSearchConfigured) ...[
                if (_algoliaHits.isNotEmpty) ...[
                  Builder(
                    builder: (context) {
                      final pairs = <(Hit, DestinationPlaceSuggestion)>[];
                      for (final h in _algoliaHits) {
                        final p = destinationSuggestionFromAlgoliaHit(h);
                        if (p != null) pairs.add((h, p));
                      }
                      if (pairs.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            'No results',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                          ),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 12),
                          Text(
                            _algoliaSearchController.text.trim().isEmpty
                                ? 'Suggested destinations'
                                : '${pairs.length} result${pairs.length == 1 ? '' : 's'}',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 8),
                          DestinationPlaceCarousel(
                            places: pairs
                                .map((e) => e.$2)
                                .toList(growable: false),
                            cardHeight: 320,
                            onIndexedPlaceTap: (index, _) =>
                                _showAlgoliaDestinationSheet(
                                  pairs[index].$1,
                                ),
                          ),
                        ],
                      );
                    },
                  ),
                ] else if (!_algoliaLoading &&
                    _algoliaSearchController.text.trim().isNotEmpty &&
                    _algoliaError == null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'No results',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
              const SizedBox(height: 32),
              FilledButton(
                onPressed: _continue,
                child: const Text('Continue to timeline'),
              ),
            ],
          ),
        ),
      ),
    );
  }

}
