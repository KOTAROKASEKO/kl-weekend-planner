import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../config/firebase_functions_config.dart';

/// Some platforms choke on `null` values in callable payloads — drop them.
Map<String, dynamic> _withoutNullValues(Map<String, dynamic> data) {
  return Map.fromEntries(data.entries.where((e) => e.value != null));
}

/// Refreshes the ID token so the callable request includes a valid Authorization
/// header (fixes intermittent `UNAUTHENTICATED` after sign-in).
Future<void> _ensureSignedInWithFreshIdToken() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    throw StateError(
      'Sign in required to use AI suggestions. Use + on the home screen first.',
    );
  }
  await user.getIdToken(true);
}

/// Calls [chatDestinationAssistant] in [kFirebaseFunctionsRegion] only.
///
/// **Do not** fall back to `us-central1`: the default
/// `https://us-central1-PROJECT.cloudfunctions.net/...` URL is a different
/// host than `asia-northeast1`. Your deployed function must match this region.
Future<HttpsCallableResult> callChatDestinationAssistant(
  Map<String, dynamic> data,
) async {
  if (kDebugMode) {
    debugPrint(
      '[chatDestinationAssistant] project=${Firebase.app().options.projectId} '
      'region=$kFirebaseFunctionsRegion',
    );
  }

  await _ensureSignedInWithFreshIdToken();

  if (kDebugMode) {
    debugPrint(
      '[chatDestinationAssistant] uid=${FirebaseAuth.instance.currentUser?.uid}',
    );
  }

  final payload = _withoutNullValues(data);

  final callable = FirebaseFunctions.instanceFor(
    region: kFirebaseFunctionsRegion,
  ).httpsCallable(
    'chatDestinationAssistant',
    options: HttpsCallableOptions(
      timeout: const Duration(seconds: 120),
    ),
  );

  try {
    final result = await callable.call(payload).timeout(
      const Duration(seconds: 120),
      onTimeout: () => throw TimeoutException(
        'AI request timed out. Check network and Firebase Functions.',
      ),
    );
    if (kDebugMode) {
      debugPrint('[chatDestinationAssistant] response received');
    }
    return result;
  } catch (e, st) {
    if (kDebugMode) {
      if (e is FirebaseFunctionsException && e.code == 'unauthenticated') {
        debugPrint(
          '[chatDestinationAssistant] UNAUTHENTICATED with a uid usually means '
          'Cloud Run IAM (Invoker), not Firebase sign-in. See functions/CLOUD_RUN_IAM.md.',
        );
      }
      debugPrint('[chatDestinationAssistant] call failed: $e\n$st');
    }
    rethrow;
  }
}

Future<HttpsCallableResult> callTripSaveAdviceAssistant(
  Map<String, dynamic> data,
) async {
  if (kDebugMode) {
    debugPrint(
      '[generateTripSaveAdvice] project=${Firebase.app().options.projectId} '
      'region=$kFirebaseFunctionsRegion',
    );
  }

  await _ensureSignedInWithFreshIdToken();

  final payload = _withoutNullValues(data);
  final callable = FirebaseFunctions.instanceFor(
    region: kFirebaseFunctionsRegion,
  ).httpsCallable(
    'generateTripSaveAdvice',
    options: HttpsCallableOptions(
      timeout: const Duration(seconds: 120),
    ),
  );

  final result = await callable.call(payload).timeout(
    const Duration(seconds: 120),
    onTimeout: () =>
        throw TimeoutException('Trip advice request timed out.'),
  );
  return result;
}
