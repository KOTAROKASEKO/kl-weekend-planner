/// Algolia credentials (Dashboard → API Keys).
///
/// Paste your **Application ID** here, or pass `--dart-define=ALGOLIA_APPLICATION_ID=...`.
/// The 32-char value is often the **search-only key** ([kAlgoliaSearchApiKeyEditable]);
/// if you get 403 errors, swap values or check the dashboard.
const String kAlgoliaApplicationIdEditable = 'K40NN8SWT1';

/// Override search key here if not using `--dart-define=ALGOLIA_SEARCH_API_KEY=...`.
const String kAlgoliaSearchApiKeyEditable =
    '1d0feee8022213b64ede2d901a663680';

const String kAlgoliaDestinationsIndexName = 'destinations index';

/// Destinations index: array field of mode ids.
/// Add to Algolia **Attributes for faceting** as filter-only, e.g.
/// `filterOnly(availableTransportation)`.
const String kAlgoliaAvailableTransportationAttribute =
    'availableTransportation';

/// Facet values in index records (must match Algolia / Firestore exactly).
const String kAlgoliaTransportGrab = 'grab';
const String kAlgoliaTransportPublicTransportation = 'publicTransportation';
const String kAlgoliaTransportCar = 'car';

String get algoliaApplicationId {
  const env = String.fromEnvironment('ALGOLIA_APPLICATION_ID', defaultValue: '');
  final t = env.trim();
  if (t.isNotEmpty) return t;
  return kAlgoliaApplicationIdEditable.trim();
}

String get algoliaSearchApiKey {
  const env = String.fromEnvironment('ALGOLIA_SEARCH_API_KEY', defaultValue: '');
  final t = env.trim();
  if (t.isNotEmpty) return t;
  return kAlgoliaSearchApiKeyEditable.trim();
}

bool get algoliaSearchConfigured =>
    algoliaApplicationId.isNotEmpty && algoliaSearchApiKey.isNotEmpty;
