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
  final List<DestinationPlaceSuggestion> _featuredSuggestions = [
    DestinationPlaceSuggestion(
      name: 'Sungai Chiling🤩',
      description:
          'KLから：約1.5時間\n'
          '🚕 Grabで入口へ移動\n'
          '🌊 川を渡りながら滝つぼで水遊び\n'
          '🍱 スナック持参で休憩しながらランチ。dim sumを下山後に🤤',
      photoUrl:
          'https://dynamic-media-cdn.tripadvisor.com/media/photo-o/11/a4/a7/fa/chiling-waterfall.jpg?w=1200&h=1200&s=1',
      transportTags: const [
        '往路: バス / Grab',
        '復路: 公共交通機関なし',
      ],
    ),
    DestinationPlaceSuggestion(
      name: 'Kanching Falls',
      description:
          'KLから：約40分\n'
          '🚕 Grabで現地へさくっと到着\n'
          '🌊 低層の滝から上段まで段階的に散策\n'
          '🍱 ピクニック向きで友だちランチに最適',
      photoUrl:
          'https://images.unsplash.com/photo-1448375240586-882707db888b?auto=format&fit=crop&w=1200&q=80',
      transportTags: const [
        '往路: バス / Grab',
        '復路: バスのみ',
      ],
    ),
    DestinationPlaceSuggestion(
      name: 'Bukit Broga',
      description:
          'KLから：約1時間\n'
          '🚕 早朝にGrabで登山口へ\n'
          '🌄 1時間前後で山頂サンライズ\n'
          '🥤 下山後に朝ごはん、帽子と水は必須',
      photoUrl:
          'https://dynamic-media-cdn.tripadvisor.com/media/photo-o/15/33/f0/2c/broga-hill.jpg?w=1200&h=1200&s=1',
      transportTags: const [
        '往路: 電車 / バス / Grab',
        '復路: Grabのみ',
      ],
    ),
  ];
  final List<DestinationPlaceSuggestion> _weekendTripSuggestions = [
    DestinationPlaceSuggestion(
      name: 'Ipoh',
      description:
          'KLから：約2〜2.5時間（ETS）\n'
          '🏛 旧市街・ストリートアート・白コーヒー\n'
          '🍜 名物料理と洞窟寺院でゆったり週末',
      photoUrl:
          'https://images.unsplash.com/photo-1579948488036-02216f2605a7?auto=format&fit=crop&w=1200&q=80',
      transportTags: const [
        '往路: 電車 / バス / Grab',
        '復路: 電車 / バス / Grab',
      ],
    ),
    DestinationPlaceSuggestion(
      name: 'Melaka',
      description:
          'KLから：約2時間（バス）\n'
          '🏛 ユネスコ世界遺産の街並み・ナイトマーケット\n'
          '🍢 ペランakan料理とリバークルーズ',
      photoUrl:
          'https://images.unsplash.com/photo-1596422846543-75c6fc197f07?auto=format&fit=crop&w=1200&q=80',
      transportTags: const [
        '往路: バス / Grab',
        '復路: バス / Grab',
      ],
    ),
    DestinationPlaceSuggestion(
      name: 'Port Dickson',
      description:
          'KLから：約1〜1.5時間\n'
          '🏖 ビーチ・リゾート・シーフード\n'
          '☀️ 日帰り〜1泊のチル週末向き',
      photoUrl:
          'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?auto=format&fit=crop&w=1200&q=80',
      transportTags: const [
        '往路: バス / Grab',
        '復路: バス / Grab',
      ],
    ),
  ];
  final Map<String, List<String>> _placeSuggestionsByCategory = const {
    'Hiking': [
      'Genting Highlands',
      'Sekinchan',
      'Bentong + Chamang Waterfall',
    ],
    'History': [
      'Georgetown (Penang)',
      'Kuala Kangsar',
      'Kuching Old Town',
    ],
    'Sea': [
      'Langkawi',
      'Perhentian Islands',
      'Redang Island',
      'Tioman Island',
    ],
  };

  /// When true (chip on), show all matching destinations.
  /// When false, only places reachable by Grab and/or public transport
  /// (Algolia facets or transportTags).
  bool _iHaveACar = true;

  @override
  void initState() {
    super.initState();
    final id = widget.initialDestinationObjectId?.trim();
    if (id != null && id.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_openDestinationFromSharedLink(id));
      });
    }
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

  _FeaturedPlaceDetail _detailFor(String placeName) {
    switch (placeName) {
      case 'Sungai Chiling':
      case 'Sungai Chiling🤩':
        return const _FeaturedPlaceDetail(
          distance: 'KLから：約1.5時間',
          difficulty: '中（びしょ濡れ確定・体力そこそこ必要）',
          latitude: 3.5699,
          longitude: 101.7423,
          outboundModes: ['バス', 'Grab'],
          returnModes: ['バス', 'Grab'],
          googleMapsUrl:
              'https://www.google.com/maps/search/?api=1&query=Sungai+Chiling+Waterfalls',
          highlights: [
            '川を何回も渡るジャングルトレッキング',
            '巨大な滝つぼで水遊びできる',
          ],
          timeline: [
            '🚕 Grabで入口へ移動',
            '🥾 川を渡りながらトレッキング',
            '🌊 滝つぼでしっかり遊ぶ',
            '🍱 休憩エリアで軽いランチ。サンドイッチとコーヒー🤤',
            '🚌 夕方にKLへ戻る（最終バス/Grab確保を先に確認）',
          ],
          tips: [
            '防水バッグと替えTシャツは必須',
            '雨が降ると足元が滑りやすい',
            'Grabの帰り待ち時間を見込んで早めに下山',
          ],
        );
      case 'Ipoh':
        return const _FeaturedPlaceDetail(
          distance: 'KLから：約2〜2.5時間',
          difficulty: '易（街歩きメイン・体力そこそこ）',
          latitude: 4.5975,
          longitude: 101.0901,
          outboundModes: ['電車', 'バス', 'Grab'],
          returnModes: ['電車', 'バス', 'Grab'],
          googleMapsUrl:
              'https://www.google.com/maps/search/?api=1&query=Ipoh+Malaysia',
          highlights: [
            '旧市街・ストリートアート',
            '白コーヒーとローカルグルメ',
            '洞窟寺院（ケック・シア・トンなど）',
          ],
          timeline: [
            '🚆 ETSまたはバスでIpohへ',
            '☕ 朝は白コーヒー＆点心',
            '🏛 旧市街を散策・写真',
            '🚌 夕方〜夜にKLへ戻る（最終便を確認）',
          ],
          tips: [
            'ETSは週末は早めに予約',
            '旧市街は歩きやすい靴がおすすめ',
            '帰りのバス・電車の時間を先に固定すると安心',
          ],
        );
      case 'Melaka':
        return const _FeaturedPlaceDetail(
          distance: 'KLから：約2時間',
          difficulty: '易（観光・食べ歩き）',
          latitude: 2.1944,
          longitude: 102.2491,
          outboundModes: ['バス', 'Grab'],
          returnModes: ['バス', 'Grab'],
          googleMapsUrl:
              'https://www.google.com/maps/search/?api=1&query=Melaka+Jonker+Street',
          highlights: [
            'オランダ広場・赤い教会',
            'ジョンカー・ナイトマーケット',
            'リバークルーズとペランakan料理',
          ],
          timeline: [
            '🚌 TBSなどからバスでMelakaへ',
            '🏛 世界遺産エリアを午前中に',
            '🍢 午後はジョンカーで食べ歩き',
            '🌙 ナイトマーケット or バスでKLへ',
          ],
          tips: [
            '週末はバス混雑・早めの席取り',
            '夕方以降はGrabも選択肢',
            '日焼け止めと帽子があると快適',
          ],
        );
      case 'Port Dickson':
        return const _FeaturedPlaceDetail(
          distance: 'KLから：約1〜1.5時間',
          difficulty: '易（リゾート・ビーチ）',
          latitude: 2.5225,
          longitude: 101.7963,
          outboundModes: ['バス', 'Grab'],
          returnModes: ['バス', 'Grab'],
          googleMapsUrl:
              'https://www.google.com/maps/search/?api=1&query=Port+Dickson+Beach',
          highlights: [
            'ビーチとリゾートエリア',
            'シーフードレストラン',
            '日帰り〜1泊のチル滞在',
          ],
          timeline: [
            '🚌 バス or GrabでPort Dicksonへ',
            '🏖 ビーチでリラックス',
            '🦐 昼はシーフード',
            '🚌 夕方にKLへ（バス本数は少なめなので要確認）',
          ],
          tips: [
            '週末は渋滞しやすいので早出がおすすめ',
            '帰りGrabは予約・相乗り検討',
            '日焼け対策と水を多めに',
          ],
        );
      case 'Kanching Falls':
        return const _FeaturedPlaceDetail(
          distance: 'KLから：約40分',
          difficulty: '易〜中（上まで行くと少し疲れる）',
          latitude: 3.2758,
          longitude: 101.7539,
          outboundModes: ['バス', 'Grab'],
          returnModes: ['バス', 'Grab'],
          googleMapsUrl:
              'https://www.google.com/maps/search/?api=1&query=Kanching+Falls',
          highlights: [
            '7段の滝を階段で順番に回れる',
            '短時間でも自然を楽しみやすい',
          ],
          timeline: [
            '🚕 Grabで現地へ移動',
            '🌊 低層の滝でゆっくり散策',
            '🪜 余裕があれば上段へチャレンジ',
            '🍱 ピクニックエリアでランチ！スパゲッティとかどう？',
            '🚌 KL行きのグラブは予約必須。バス停は近いが本当に来るのか不明',
          ],
          tips: [
            '週末は混みやすいので午前中着がおすすめ',
            '上段は汗をかくので飲み物多め',
            '濡れてもいいサンダルが便利',
          ],
        );
      default:
        return const _FeaturedPlaceDetail(
          distance: 'KLから：約1時間',
          difficulty: '易（初心者OK・短時間で登頂可能）',
          latitude: 2.9496,
          longitude: 101.9021,
          outboundModes: ['電車', 'バス', 'Grab'],
          returnModes: ['電車', 'バス', 'Grab'],
          googleMapsUrl:
              'https://www.google.com/maps/search/?api=1&query=Broga+Hill',
          highlights: [
            '草原の丘でサンライズ絶景',
            '短時間ハイクで達成感がある',
          ],
          timeline: [
            '🚕 早朝にGrabで登山口へ',
            '🥾 1時間前後で山頂へ',
            '🌄 サンライズ撮影タイム',
            '🍜 下山後にローカル朝ごはん。dim sumとか最高やで！！',
            '🚌 Grab割と捕観やすい',
          ],
          tips: [
            '朝は暗いので小型ライトが安心',
            '日差し対策に帽子と日焼け止め',
            '雨の日はぬかるみやすいので滑りにくい靴を選ぶ',
          ],
        );
    }
  }

  Future<void> _showPlaceDetailSheet(DestinationPlaceSuggestion place) async {
    final detail = _detailFor(place.name);
    final colorScheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (place.photoUrl != null && place.photoUrl!.isNotEmpty)
                    SizedBox(
                      width: double.infinity,
                      child: NetworkImageBlurredFrame(
                        imageUrl: place.photoUrl!,
                        height: 180,
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    place.name,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _infoChip('⏱ ${detail.distance}'),
                      _infoChip('💪 ${detail.difficulty}'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _sectionTitle(context, 'Highlights'),
                  ...detail.highlights.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('• $item'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _sectionTitle(context, 'Timeline'),
                  ...detail.timeline.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        item,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _sectionTitle(context, 'Transport (from city center)'),
                  const SizedBox(height: 6),
                  Text(
                    'Start point assumption: a well-connected city area (e.g. KL central).',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '往路',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: detail.outboundModes
                        .map((mode) => _transportModeChip(mode))
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '復路（KLに戻る）',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: detail.returnModes
                        .map((mode) => _transportModeChip(mode))
                        .toList(),
                  ),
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
                          target: LatLng(detail.latitude, detail.longitude),
                          zoom: 13,
                        ),
                        markers: {
                          Marker(
                            markerId: MarkerId(place.name),
                            position: LatLng(detail.latitude, detail.longitude),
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
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          detail.googleMapsUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                color: colorScheme.primary,
                              ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: () => _openInMapApp(detail.googleMapsUrl),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('アプリで見る'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _sectionTitle(context, 'Tips'),
                  ...detail.tips.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '⚠️ $item',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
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

  Widget _transportModeChip(String mode) {
    IconData icon;
    switch (mode) {
      case '電車':
        icon = Icons.train_outlined;
        break;
      case 'バス':
        icon = Icons.directions_bus_outlined;
        break;
      default:
        icon = Icons.local_taxi_outlined;
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: colorScheme.surfaceContainerHighest,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(
            mode,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ],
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
                            '${pairs.length} result${pairs.length == 1 ? '' : 's'}',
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
              const SizedBox(height: 12),
              Text(
                'Near KL',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              DestinationPlaceCarousel(
                places: _featuredSuggestions,
                cardHeight: 320,
                onPlaceTap: _showPlaceDetailSheet,
              ),
              const SizedBox(height: 16),
              Text(
                'Weekend trip',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              DestinationPlaceCarousel(
                places: _weekendTripSuggestions,
                cardHeight: 320,
                onPlaceTap: _showPlaceDetailSheet,
              ),
              const SizedBox(height: 16),
              Text(
                'A bit far',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              ..._placeSuggestionsByCategory.entries.map((entry) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.key,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 40,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: entry.value.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final place = entry.value[index];
                            final selected = _toController.text.trim() == place;
                            return ChoiceChip(
                              label: Text(place),
                              selected: selected,
                              side: BorderSide(color: colorScheme.outlineVariant),
                              onSelected: (_) {
                                setState(() {
                                  _toController.text = place;
                                });
                                _formKey.currentState?.validate();
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              }),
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

class _FeaturedPlaceDetail {
  const _FeaturedPlaceDetail({
    required this.distance,
    required this.difficulty,
    required this.latitude,
    required this.longitude,
    required this.outboundModes,
    required this.returnModes,
    required this.googleMapsUrl,
    required this.highlights,
    required this.timeline,
    required this.tips,
  });

  final String distance;
  final String difficulty;
  final double latitude;
  final double longitude;
  final List<String> outboundModes;
  final List<String> returnModes;
  final String googleMapsUrl;
  final List<String> highlights;
  final List<String> timeline;
  final List<String> tips;
}
