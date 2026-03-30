import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/destination_place_suggestion.dart';

/// Curated destinations for browse / search (e.g. Algolia sync later).
const String kDestinationsCollection = 'destinations';

Map<String, dynamic> buildDestinationCatalogDocument(
  DestinationPlaceSuggestion p, {
  required String source,
  String? googleMapsUriOverride,
  double? latitude,
  double? longitude,
}) {
  final map = <String, dynamic>{
    'name': p.name,
    'description': p.description,
    'transportTags': p.transportTags,
    'createdAt': FieldValue.serverTimestamp(),
    'source': source,
  };
  if (p.photoUrl != null && p.photoUrl!.trim().isNotEmpty) {
    map['photoUrl'] = p.photoUrl;
  }
  if (p.routeFromPrevious.trim().isNotEmpty) {
    map['routeFromPrevious'] = p.routeFromPrevious;
  }
  final mapsUri = (p.googleMapsUri != null && p.googleMapsUri!.trim().isNotEmpty)
      ? p.googleMapsUri!.trim()
      : googleMapsUriOverride?.trim();
  if (mapsUri != null && mapsUri.isNotEmpty) {
    map['googleMapsUri'] = mapsUri;
  }
  if (p.formattedAddress != null && p.formattedAddress!.trim().isNotEmpty) {
    map['formattedAddress'] = p.formattedAddress;
  }
  if (p.rating != null) map['rating'] = p.rating;
  if (p.userRatingsTotal != null) {
    map['userRatingsTotal'] = p.userRatingsTotal;
  }
  if (latitude != null) map['latitude'] = latitude;
  if (longitude != null) map['longitude'] = longitude;
  return map;
}
