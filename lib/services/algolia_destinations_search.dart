import 'package:algoliasearch/algoliasearch_lite.dart';

import '../config/algolia_config.dart';
import '../models/destination_place_suggestion.dart';

/// Keywords for [Hit] records that may not have [kAlgoliaAvailableTransportationAttribute] set.
final RegExp _publicTransportJa = RegExp(
  r'電車|バス|MRT|LRT|KTM|monorail|公共交通',
  caseSensitive: false,
);
final RegExp _publicTransportEn = RegExp(
  r'\b(bus|train|transit)\b',
  caseSensitive: false,
);

/// Parses Algolia [Hit] records shaped like Firestore `destinations` docs.
DestinationPlaceSuggestion? destinationSuggestionFromAlgoliaHit(Hit hit) {
  final name = hit['name']?.toString().trim() ?? '';
  if (name.isEmpty) return null;
  final tags = hit['transportTags'];
  final transportTags = tags is List
      ? tags.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
      : const <String>[];
  final avail = hit['availableTransportation'];
  final availableTransportation = avail is List
      ? avail.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
      : const <String>[];
  return DestinationPlaceSuggestion(
    name: name,
    description: hit['description']?.toString() ?? '',
    routeFromPrevious: hit['routeFromPrevious']?.toString() ?? '',
    photoUrl: hit['photoUrl']?.toString(),
    googleMapsUri: hit['googleMapsUri']?.toString(),
    transportTags: transportTags,
    availableTransportation: availableTransportation,
  );
}

double? _numToDouble(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '');
}

/// Optional map / sheet helpers for hits from the catalog index.
({double? lat, double? lng, String? googleMapsUrl}) geoFromAlgoliaHit(
  Hit hit,
) {
  final uri = hit['googleMapsUri']?.toString().trim();
  return (
    lat: _numToDouble(hit['latitude']),
    lng: _numToDouble(hit['longitude']),
    googleMapsUrl: uri != null && uri.isNotEmpty ? uri : null,
  );
}

/// True if the user can reach this place without a private car (Grab and/or public transport).
///
/// Uses [kAlgoliaAvailableTransportationAttribute] when present; otherwise infers from
/// `transportTags` (same idea as server-side sync for missing facets).
bool hitAccessibleWithoutCar(Hit hit) {
  final avail = hit['availableTransportation'];
  if (avail is List && avail.isNotEmpty) {
    final modes = avail.map((e) => e.toString().trim()).toSet();
    if (modes.contains(kAlgoliaTransportGrab)) return true;
    if (modes.contains(kAlgoliaTransportPublicTransportation)) return true;
    return false;
  }
  return _nonCarAccessFromTransportTags(hit['transportTags']);
}

bool _nonCarAccessFromTransportTags(Object? transportTags) {
  if (transportTags is! List) return false;
  final text = transportTags.map((e) => e.toString()).join(' ');
  final lower = text.toLowerCase();
  if (lower.contains('grab')) return true;
  if (_publicTransportJa.hasMatch(text)) return true;
  if (_publicTransportEn.hasMatch(lower)) return true;
  return false;
}

class AlgoliaDestinationsSearch {
  AlgoliaDestinationsSearch._();

  static const int _maxHits = 20;
  /// Extra rows when filtering out car-only (Grab / public transport).
  static const int _poolNoCar = 120;

  static SearchClient? _client;

  static SearchClient? _ensureClient() {
    if (!algoliaSearchConfigured) return null;
    _client ??= SearchClient(
      appId: algoliaApplicationId,
      apiKey: algoliaSearchApiKey,
    );
    return _client;
  }

  /// Returns null if Algolia is not configured ([algoliaSearchConfigured] is false).
  ///
  /// When [requireNonCarOnlyAccess] is true (no private car), results are limited to
  /// destinations reachable by Grab and/or public transport ([hitAccessibleWithoutCar]).
  ///
  /// Index facet `availableTransportation` is often missing on older records, so we
  /// fetch a larger pool and filter using facets **or** `transportTags` (no Algolia facet filter).
  static Future<SearchResponse?> searchDestinations(
    String query, {
    bool requireNonCarOnlyAccess = false,
  }) async {
    final c = _ensureClient();
    if (c == null) return null;
    final q = query.trim().toLowerCase();

    final res = await c.searchIndex(
      request: SearchForHits(
        indexName: kAlgoliaDestinationsIndexName,
        query: q.isEmpty ? null : q,
        hitsPerPage:
            requireNonCarOnlyAccess ? _poolNoCar : _maxHits,
      ),
    );

    if (!requireNonCarOnlyAccess) return res;

    final filtered = res.hits
        .where(hitAccessibleWithoutCar)
        .take(_maxHits)
        .toList(growable: false);
    return SearchResponse(
      hits: filtered,
      nbHits: filtered.length,
      hitsPerPage: _maxHits,
      page: res.page,
      query: res.query,
      processingTimeMS: res.processingTimeMS,
      params: res.params,
    );
  }

  /// Single record by Algolia [Hit.objectID] (same as Firestore doc id when synced).
  static Future<Hit?> getDestinationByObjectId(String objectId) async {
    final c = _ensureClient();
    if (c == null) return null;
    final trimmed = objectId.trim();
    if (trimmed.isEmpty) return null;
    final escaped = trimmed.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    final res = await c.searchIndex(
      request: SearchForHits(
        indexName: kAlgoliaDestinationsIndexName,
        filters: 'objectID:"$escaped"',
        hitsPerPage: 1,
      ),
    );
    if (res.hits.isEmpty) return null;
    return res.hits.first;
  }

  static void disposeClient() {
    _client?.dispose();
    _client = null;
  }
}
