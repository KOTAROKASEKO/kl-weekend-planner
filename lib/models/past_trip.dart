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
    this.stops,
    this.legModes,
    this.legLeaveAt24h,
  });

  final String id;
  final String title;
  final String subtitle;
  final DateTime? createdAt;
  final String? leaveAtLabel;

  /// One checklist per destination, in order (same length as number of stops when present).
  final List<List<TripChecklistRow>>? checklistByDestination;

  /// Full stop list in timeline order, including start and destination.
  final List<String>? stops;

  /// One transport mode label per leg (stops.length - 1 when fully populated).
  final List<String>? legModes;

  /// One HH:mm string per leg, nullable per item.
  final List<String?>? legLeaveAt24h;
}
