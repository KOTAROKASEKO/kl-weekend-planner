/// Custom URL scheme for opening a shared destination in-app (not Google Maps).
///
/// Format: `maketravel://destination/<objectID>` (Algolia `objectID`).
const String kAppDestinationScheme = 'maketravel';
const String kAppDestinationHost = 'destination';

String shareDestinationDeepLink(String objectId) {
  final id = objectId.trim();
  final encoded = Uri.encodeComponent(id);
  return '$kAppDestinationScheme://$kAppDestinationHost/$encoded';
}

/// Returns Algolia object id from app link, or null if not a destination link.
String? parseDestinationObjectId(Uri uri) {
  if (uri.scheme != kAppDestinationScheme) return null;

  final q =
      uri.queryParameters['objectID'] ??
      uri.queryParameters['objectId'] ??
      uri.queryParameters['id'];
  if (q != null && q.trim().isNotEmpty) return q.trim();

  if (uri.host == kAppDestinationHost && uri.pathSegments.isNotEmpty) {
    return Uri.decodeComponent(uri.pathSegments.first);
  }

  if (uri.pathSegments.length >= 2 && uri.pathSegments.first == kAppDestinationHost) {
    return Uri.decodeComponent(uri.pathSegments[1]);
  }

  return null;
}
