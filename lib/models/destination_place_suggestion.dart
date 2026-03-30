/// One suggested destination from [chatDestinationAssistant], optionally
/// enriched with Google Maps (Place Details) reviews.
class PlaceReviewSnippet {
  const PlaceReviewSnippet({
    required this.author,
    required this.rating,
    required this.text,
    this.relativeTime,
  });

  final String author;
  final double rating;
  final String text;
  final String? relativeTime;

  static PlaceReviewSnippet? tryParse(Map<String, dynamic> map) {
    final text = _string(map['text']);
    if (text.isEmpty) return null;
    return PlaceReviewSnippet(
      author: _string(map['author']),
      rating: _double(map['rating']) ?? 0,
      text: text,
      relativeTime: _optionalString(map['relativeTime']),
    );
  }
}

class DestinationPlaceSuggestion {
  DestinationPlaceSuggestion({
    required this.name,
    required this.description,
    this.routeFromPrevious = '',
    this.rating,
    this.userRatingsTotal,
    this.formattedAddress,
    this.googleMapsUri,
    this.photoUrl,
    this.transportTags = const [],
    this.availableTransportation = const [],
    this.reviews = const [],
  });

  final String name;
  final String description;
  /// How to get here from the previous timeline stop (from AI for suggestion cards).
  final String routeFromPrevious;
  final double? rating;
  final int? userRatingsTotal;
  final String? formattedAddress;
  final String? googleMapsUri;
  /// HTTPS URL from Places Photo API (includes key query param from backend).
  final String? photoUrl;
  /// Optional short chips shown on suggestion cards.
  final List<String> transportTags;
  /// Modes available for this destination (e.g. Algolia `availableTransportation`).
  final List<String> availableTransportation;
  final List<PlaceReviewSnippet> reviews;

  static DestinationPlaceSuggestion? tryParse(Map<String, dynamic> map) {
    final name = _string(map['name']);
    if (name.isEmpty) return null;
    final reviewsRaw = map['reviews'];
    final reviews = <PlaceReviewSnippet>[];
    if (reviewsRaw is List) {
      for (final e in reviewsRaw) {
        if (e is Map) {
          final m = Map<String, dynamic>.from(
            e.map((k, v) => MapEntry(k.toString(), v)),
          );
          final r = PlaceReviewSnippet.tryParse(m);
          if (r != null) reviews.add(r);
        }
      }
    }
    return DestinationPlaceSuggestion(
      name: name,
      description: _string(map['description']),
      routeFromPrevious: _string(map['routeFromPrevious']),
      rating: _double(map['rating']),
      userRatingsTotal: _int(map['userRatingsTotal']),
      formattedAddress: _optionalString(map['formattedAddress']),
      googleMapsUri: _optionalString(map['googleMapsUri']),
      photoUrl: _optionalString(map['photoUrl']),
      transportTags: _stringList(map['transportTags']),
      availableTransportation: _stringList(map['availableTransportation']),
      reviews: reviews,
    );
  }
}

String _string(dynamic v) {
  if (v == null) return '';
  return v.toString().trim();
}

String? _optionalString(dynamic v) {
  final s = _string(v);
  return s.isEmpty ? null : s;
}

double? _double(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

int? _int(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.round();
  return int.tryParse(v.toString());
}

List<String> _stringList(dynamic v) {
  if (v is! List) return const [];
  return v.map((e) => _string(e)).where((s) => s.isNotEmpty).toList();
}

/// Parses the `places` array from a Cloud Functions callable payload.
List<DestinationPlaceSuggestion> parseDestinationPlacesFromCallable(
  dynamic data,
) {
  if (data == null) return [];
  if (data is! Map) return [];
  final raw = data['places'];
  if (raw is! List) return [];
  final out = <DestinationPlaceSuggestion>[];
  for (final e in raw) {
    if (e is Map) {
      final m = Map<String, dynamic>.from(
        e.map((k, v) => MapEntry(k.toString(), v)),
      );
      final p = DestinationPlaceSuggestion.tryParse(m);
      if (p != null) out.add(p);
    }
  }
  return out;
}
