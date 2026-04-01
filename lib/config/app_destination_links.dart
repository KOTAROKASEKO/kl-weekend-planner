/// Share links use Firebase Hosting (tappable https:// in chat apps).
/// In-app / fallback: `maketravel://destination/<objectID>` (Algolia `objectID`).
///
/// Hosting serves `/destination/<id>` and redirects to the custom scheme for the app.
const String kAppDestinationScheme = 'maketravel';
const String kAppDestinationHost = 'destination';

/// Production host for [shareDestinationDeepLink] (no scheme, no path).
const String kDestinationShareHost =
    'kl-weekend-planner--ichinoyu.us-east4.hosted.app';

String get kDestinationShareBaseUrl => 'https://$kDestinationShareHost';

/// Public URL shared in chat (https — linkifies in most apps).
String shareDestinationDeepLink(String objectId) {
  final id = objectId.trim();
  if (id.isEmpty) return kDestinationShareBaseUrl;
  final encoded = Uri.encodeComponent(id);
  return '$kDestinationShareBaseUrl/destination/$encoded';
}

/// Public URL for a saved trip under `users/{uid}/trips/{tripId}`.
///
/// Example:
/// `https://<host>/trips/<uid>/<tripId>`
String shareTripDeepLink({
  required String uid,
  required String tripId,
}) {
  final u = uid.trim();
  final t = tripId.trim();
  if (u.isEmpty || t.isEmpty) return kDestinationShareBaseUrl;
  return '$kDestinationShareBaseUrl/trips/${Uri.encodeComponent(u)}/${Uri.encodeComponent(t)}';
}

bool _isDestinationShareHost(String host) {
  const fromEnv = String.fromEnvironment('DESTINATION_SHARE_HOST', defaultValue: '');
  if (fromEnv.trim().isNotEmpty) {
    return host == fromEnv.trim();
  }
  return host == kDestinationShareHost;
}

/// Resolves Algolia object id from app / web share URL.
String? parseDestinationObjectId(Uri uri) {
  // https://…/destination/<objectID> (Firebase Hosting)
  if (uri.scheme == 'https' || uri.scheme == 'http') {
    if (_isDestinationShareHost(uri.host)) {
      if (uri.pathSegments.length >= 2 && uri.pathSegments.first == 'destination') {
        return Uri.decodeComponent(uri.pathSegments[1]);
      }
    }
  }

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
