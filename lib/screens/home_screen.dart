import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/past_trip.dart';
import '../widgets/auth_bottom_sheet.dart';
import 'trip_timeline_screen.dart';
import 'where_you_travel_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

int _checklistCount(PastTrip trip) {
  final lists = trip.checklistByDestination;
  if (lists == null) return 0;
  var n = 0;
  for (final list in lists) {
    n += list.length;
  }
  return n;
}

({String from, String to}) _routeEndpointsFromTrip(PastTrip trip) {
  final storedStops = trip.stops ?? const [];
  if (storedStops.length >= 2) {
    return (from: storedStops.first, to: storedStops.last);
  }
  final parts = trip.title.split('→').map((s) => s.trim()).toList();
  if (parts.length >= 2 && parts.first.isNotEmpty && parts.last.isNotEmpty) {
    return (from: parts.first, to: parts.last);
  }
  final fallback = trip.title.trim().isEmpty ? 'home' : trip.title.trim();
  return (from: 'home', to: fallback);
}

class _HomeScreenState extends State<HomeScreen> {
  final List<PastTrip> _pastTrips = [];
  final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>
      _planFeedbackSubs = {};

  /// Shows a snackbar when the Cloud Function writes [planFeedback] (may take ~1 min).
  /// Skips trips that already had feedback when we subscribed (avoid stale popups).
  void _watchPlanFeedbackForTrip(String tripId) {
    _planFeedbackSubs[tripId]?.cancel();
    var sawWithoutFeedback = false;
    _planFeedbackSubs[tripId] = FirebaseFirestore.instance
        .collection('trips')
        .doc(tripId)
        .snapshots()
        .listen((snap) {
      final text = snap.data()?['planFeedback'] as String?;
      final has = text != null && text.trim().isNotEmpty;
      if (!has) {
        sawWithoutFeedback = true;
        return;
      }
      if (!sawWithoutFeedback) {
        return;
      }
      _planFeedbackSubs.remove(tripId)?.cancel();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(text.trim()),
          duration: const Duration(seconds: 14),
        ),
      );
    });
    unawaited(
      Future<void>.delayed(const Duration(minutes: 5), () {
        if (!mounted) return;
        _planFeedbackSubs.remove(tripId)?.cancel();
      }),
    );
  }

  @override
  void dispose() {
    for (final s in _planFeedbackSubs.values) {
      s.cancel();
    }
    _planFeedbackSubs.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Make Travel'),
        backgroundColor: colorScheme.inversePrimary,
      ),
      body: _pastTrips.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.map_outlined,
                      size: 64,
                      color: colorScheme.outline,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Create an amazing trip plan!',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tap + to plan a weekend trip. Your finished plans will show up here.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _pastTrips.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final trip = _pastTrips[index];
                return ListTile(
                  leading: CircleAvatar(
                    child: Text(trip.title.isNotEmpty ? trip.title[0].toUpperCase() : '?'),
                  ),
                  title: Text(trip.title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(trip.subtitle),
                      if (trip.leaveAtLabel != null || _checklistCount(trip) > 0)
                        Text(
                          [
                            if (trip.leaveAtLabel != null)
                              'Leave ${trip.leaveAtLabel}',
                            if (_checklistCount(trip) > 0)
                              '${_checklistCount(trip)} checklist item'
                                  '${_checklistCount(trip) == 1 ? '' : 's'}',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                  isThreeLine: trip.leaveAtLabel != null || _checklistCount(trip) > 0,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final endpoints = _routeEndpointsFromTrip(trip);
                    final PastTrip? updated = await Navigator.of(context).push<PastTrip>(
                      MaterialPageRoute(
                        builder: (context) => TripTimelineScreen(
                          startingPoint: endpoints.from,
                          mainDestination: endpoints.to,
                          initialStops: trip.stops,
                          initialLegModes: trip.legModes,
                          initialLegLeaveAt24h: trip.legLeaveAt24h,
                          tripId: trip.id,
                        ),
                      ),
                    );
                    if (!context.mounted || updated == null) return;
                    setState(() {
                      _pastTrips[index] = updated;
                    });
                    _watchPlanFeedbackForTrip(updated.id);
                  },
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          if (FirebaseAuth.instance.currentUser == null) {
            final signedIn = await showAuthBottomSheet(context);
            if (!context.mounted) return;
            if (!signedIn) return;
          }
          if (!context.mounted) return;
          final PastTrip? saved = await Navigator.of(context).push<PastTrip>(
            MaterialPageRoute(
              builder: (context) => const WhereYouTravelScreen(),
            ),
          );
          if (!context.mounted) return;
          if (saved != null) {
            setState(() => _pastTrips.insert(0, saved));
            _watchPlanFeedbackForTrip(saved.id);
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
