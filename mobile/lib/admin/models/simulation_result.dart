import 'simulation_selection.dart';

enum SimulationStatus { completed }

enum SimulationDemandCategory { quieter, normal, busier, insufficientData }

enum SimulationEventStatus { accepted, suppressedCooldown }

class SimulationDemandSnapshot {
  final int currentScore;
  final double ratio;
  final SimulationDemandCategory category;
  final DateTime calculatedAt;

  SimulationDemandSnapshot._(Map<String, dynamic> json)
    : currentScore = _integer(json, 'current_score', min: 0),
      ratio = _decimal(json, 'ratio'),
      category = switch (json['category']) {
        'QUIETER' => SimulationDemandCategory.quieter,
        'NORMAL' => SimulationDemandCategory.normal,
        'BUSIER' => SimulationDemandCategory.busier,
        'INSUFFICIENT_DATA' => SimulationDemandCategory.insufficientData,
        _ => throw const FormatException('Invalid category'),
      },
      calculatedAt = _timestamp(json, 'calculated_at');
}

class SimulationEventOutcome {
  final int participantNo;
  final SimulationEventStatus status;
  final int points;
  final DateTime serverTimestamp;

  SimulationEventOutcome._(Map<String, dynamic> json, this.status)
    : participantNo = _integer(json, 'participant_no', min: 1),
      points = _integer(json, 'points', min: 0),
      serverTimestamp = _timestamp(json, 'server_timestamp');
}

class SimulationResult {
  final String runId;
  final SimulationStatus status;
  final SimulationScenario scenario;
  final SimulationFixture fixture;
  final int lineId;
  final int stopId;
  final int syntheticUserPoolSize;
  final int activeParticipantCount;
  final double baselineScore;
  final int baselineSlot;
  final SimulationDemandSnapshot before;
  final SimulationDemandSnapshot after;
  final List<SimulationEventOutcome> acceptedEvents;
  final List<SimulationEventOutcome> suppressedEvents;

  SimulationResult.fromJson(
    Map<String, dynamic> json, {
    required this.scenario,
    required this.fixture,
  }) : runId = _runId(json),
       status = json['status'] == 'completed'
           ? SimulationStatus.completed
           : throw const FormatException('Invalid status'),
       lineId = _integer(json, 'line_id', min: 1),
       stopId = _integer(json, 'stop_id', min: 1),
       syntheticUserPoolSize = _integer(
         json,
         'synthetic_user_pool_size',
         min: 0,
       ),
       activeParticipantCount = _integer(
         json,
         'active_participant_count',
         min: 0,
       ),
       baselineScore = _decimal(json, 'baseline_score', positive: true),
       baselineSlot = _integer(json, 'baseline_slot', min: 0, max: 95),
       before = SimulationDemandSnapshot._(_object(json['before'], 'before')),
       after = SimulationDemandSnapshot._(_object(json['after'], 'after')),
       acceptedEvents = _events(
         json,
         'accepted_events',
         'ACCEPTED',
         SimulationEventStatus.accepted,
       ),
       suppressedEvents = _events(
         json,
         'suppressed_events',
         'SUPPRESSED_COOLDOWN',
         SimulationEventStatus.suppressedCooldown,
       ) {
    if (json['scenario'] != scenario.wireValue ||
        json['fixture'] != fixture.wireValue) {
      throw const FormatException(
        'Simulation response does not match the request',
      );
    }
    if (activeParticipantCount > syntheticUserPoolSize) {
      throw const FormatException('Participant count exceeds pool size');
    }
  }
}

final _uuid = RegExp(
  r'^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$',
);

String _runId(Map<String, dynamic> json) {
  final value = json['run_id'];
  if (value is! String || value.length != 36 || !_uuid.hasMatch(value)) {
    throw const FormatException('Invalid run_id');
  }
  return value;
}

Map<String, dynamic> _object(Object? value, String field) {
  if (value is! Map<String, dynamic>) throw FormatException('Invalid $field');
  return value;
}

int _integer(
  Map<String, dynamic> json,
  String field, {
  required int min,
  int max = 9007199254740991,
}) {
  final value = json[field];
  if (value is! num ||
      !value.isFinite ||
      value < min ||
      value > max ||
      value != value.truncateToDouble()) {
    throw FormatException('Invalid $field');
  }
  return value.toInt();
}

double _decimal(
  Map<String, dynamic> json,
  String field, {
  bool positive = false,
}) {
  final value = json[field];
  if (value is! num ||
      !value.isFinite ||
      value < 0 ||
      (positive && value == 0)) {
    throw FormatException('Invalid $field');
  }
  return value.toDouble();
}

final _dateTime = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)?$',
);

DateTime _timestamp(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String) throw FormatException('Invalid $field');
  final match = _dateTime.firstMatch(value);
  if (match == null || match.end != value.length) {
    throw FormatException('Invalid $field');
  }
  final raw = List.generate(6, (index) => int.parse(match[index + 1]!));
  final calendar = DateTime.utc(raw[0], raw[1], raw[2], raw[3], raw[4], raw[5]);
  if (raw[0] == 0 ||
      calendar.month != raw[1] ||
      calendar.day != raw[2] ||
      calendar.hour != raw[3] ||
      calendar.minute != raw[4] ||
      calendar.second != raw[5]) {
    throw FormatException('Invalid $field');
  }
  return DateTime.parse(value);
}

List<SimulationEventOutcome> _events(
  Map<String, dynamic> json,
  String field,
  String wireStatus,
  SimulationEventStatus status,
) {
  final values = json[field];
  if (values is! List) throw FormatException('Invalid $field');
  return List.unmodifiable(
    values.map((value) {
      final event = _object(value, field);
      if (event['status'] != wireStatus) {
        throw FormatException('Invalid $field status');
      }
      return SimulationEventOutcome._(event, status);
    }),
  );
}
