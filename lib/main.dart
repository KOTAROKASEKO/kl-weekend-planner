import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';

import 'config/app_destination_links.dart';
import 'firebase_options.dart';
import 'screens/home_screen.dart';
import 'screens/where_you_travel_screen.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    _appLinks = AppLinks();
    unawaited(_initAppLinks());
  }

  Future<void> _initAppLinks() async {
    final initial = await _appLinks.getInitialLink();
    if (initial != null) {
      _handleDestinationLink(initial);
    }
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleDestinationLink,
      onError: (Object e, StackTrace st) {
        debugPrint('App link stream error: $e\n$st');
      },
    );
  }

  void _handleDestinationLink(Uri uri) {
    final objectId = parseDestinationObjectId(uri);
    if (objectId == null || objectId.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = _rootNavigatorKey.currentState;
      if (nav == null) return;
      nav.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => WhereYouTravelScreen(
            initialDestinationObjectId: objectId,
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    final sub = _linkSubscription;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _rootNavigatorKey,
      title: 'Make Travel',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
