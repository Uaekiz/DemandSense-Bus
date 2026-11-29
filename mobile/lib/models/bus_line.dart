import 'bus_stop.dart';

class BusLine {
  final int id;
  final String code;
  final String name;
  final List<BusStop> stops;

  const BusLine({
    required this.id,
    required this.code,
    required this.name,
    this.stops = const [],
  });

  factory BusLine.fromJson(Map<String, dynamic> json) {
    final stopsJson = json['stops'] as List<dynamic>?;

    return BusLine(
      id: json['id'] as int,
      code: json['code'] as String,
      name: json['name'] as String,
      stops:
          stopsJson
              ?.map((stop) => BusStop.fromJson(stop as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'code': code,
      'name': name,
      'stops': stops.map((stop) => stop.toJson()).toList(),
    };
  }
}
