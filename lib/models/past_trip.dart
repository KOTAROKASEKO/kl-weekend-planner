import 'package:cloud_firestore/cloud_firestore.dart';

class TripChecklistRow {
  TripChecklistRow({required this.text, required this.done});

  final String text;
  final bool done;
}

class PastTrip {
  PastTrip({
    required this.id,
    required this.title,
    required this.subtitle,
    this.createdAt,
    this.leaveAtLabel,
    this.checklistByDestination,
    this.notesByDestination,
    this.stops,
    this.legModes,
    this.legLeaveAt24h,
  });

  /// Builds a [PastTrip] from a `trips/{id}` document written by [TripTimelineScreen].
  factory PastTrip.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (data == null) {
      return PastTrip(id: doc.id, title: 'Trip', subtitle: '');
    }

    final createdRaw = data['createdAt'];
    DateTime? createdAt;
    if (createdRaw is Timestamp) {
      createdAt = createdRaw.toDate();
    }

    final stopsRaw = data['stops'];
    List<String>? stops;
    if (stopsRaw is List) {
      stops = stopsRaw.map((e) => e.toString()).toList();
    }

    final legModesRaw = data['legModes'];
    List<String>? legModes;
    if (legModesRaw is List) {
      legModes = legModesRaw.map((e) => e.toString()).toList();
    }

    final legLeaveRaw = data['legLeaveAt24h'];
    List<String?>? legLeaveAt24h;
    if (legLeaveRaw is List) {
      legLeaveAt24h = legLeaveRaw.map<String?>((e) {
        if (e == null) return null;
        return e.toString();
      }).toList();
    }

    List<List<TripChecklistRow>>? checklistByDestination;
    final checklistRaw = data['checklistByDestination'];
    if (checklistRaw is List) {
      checklistByDestination = checklistRaw.map((outer) {
        if (outer is! List) return <TripChecklistRow>[];
        return outer.map((row) {
          if (row is Map) {
            final m = Map<String, dynamic>.from(row);
            return TripChecklistRow(
              text: m['text']?.toString() ?? '',
              done: m['done'] == true,
            );
          }
          return TripChecklistRow(text: '', done: false);
        }).toList();
      }).toList();
    }

    List<String>? notesByDestination;
    final notesRaw = data['notesByDestination'];
    if (notesRaw is List) {
      notesByDestination = notesRaw.map((e) => e?.toString() ?? '').toList();
    }

    return PastTrip(
      id: doc.id,
      title: data['title']?.toString() ?? 'Trip',
      subtitle: data['subtitle']?.toString() ?? '',
      createdAt: createdAt,
      leaveAtLabel: data['leaveAtLabel']?.toString(),
      checklistByDestination: checklistByDestination,
      notesByDestination: notesByDestination,
      stops: stops,
      legModes: legModes,
      legLeaveAt24h: legLeaveAt24h,
    );
  }

  final String id;
  final String title;
  final String subtitle;
  final DateTime? createdAt;
  final String? leaveAtLabel;

  /// One checklist per destination, in order (same length as number of stops when present).
  final List<List<TripChecklistRow>>? checklistByDestination;

  /// One free note text per destination, in timeline order.
  final List<String>? notesByDestination;

  /// Full stop list in timeline order, including start and destination.
  final List<String>? stops;

  /// One transport mode label per leg (stops.length - 1 when fully populated).
  final List<String>? legModes;

  /// One HH:mm string per leg, nullable per item.
  final List<String?>? legLeaveAt24h;
}
