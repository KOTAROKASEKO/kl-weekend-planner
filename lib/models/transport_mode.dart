import 'package:flutter/material.dart';

enum TransportMode {
  grab,
  car,
  train,
  walk,
  bicycle,
}

extension TransportModeX on TransportMode {
  String get label => switch (this) {
        TransportMode.grab => 'Grab',
        TransportMode.car => 'Car',
        TransportMode.train => 'Train',
        TransportMode.walk => 'Walk',
        TransportMode.bicycle => 'Bicycle',
      };

  IconData get icon => switch (this) {
        TransportMode.grab => Icons.local_taxi_outlined,
        TransportMode.car => Icons.directions_car_outlined,
        TransportMode.train => Icons.train_outlined,
        TransportMode.walk => Icons.directions_walk,
        TransportMode.bicycle => Icons.pedal_bike_outlined,
      };
}
