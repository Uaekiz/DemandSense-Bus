import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/models/auth_response.dart';
import 'package:demandsense_bus/models/bus_line.dart';
import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

void main() {
  group('Authentication model', () {
    test('Parses login response', () {
      final response = AuthResponse.fromJson({
        'access_token': 'mock-token',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': 1,
          'email': 'demo@demandsense.local',
          'display_name': 'Demo User',
          'role': 'user',
        },
      });

      expect(response.accessToken, 'mock-token');
      expect(response.expiresIn, 3600);
      expect(response.user.displayName, 'Demo User');
    });
  });

  group('Bus line model', () {
    test('Parses line without stops', () {
      final line = BusLine.fromJson({
        'id': 1,
        'code': '19K',
        'name': 'Kampüs / Merkez',
      });

      expect(line.code, '19K');
      expect(line.stops, isEmpty);
    });

    test('Parses line detail with stops', () {
      final line = BusLine.fromJson({
        'id': 1,
        'code': '19K',
        'name': 'Kampüs / Merkez',
        'stops': [
          {'id': 101, 'name': 'Mühendislik Fakültesi Durağı', 'sequence': 2},
        ],
      });

      expect(line.stops.length, 1);
      expect(line.stops.first.id, 101);
      expect(line.stops.first.sequence, 2);
    });
  });

  group('Demand model', () {
    Map<String, dynamic> demandJson({
      required String category,
      required num? baseline,
      required num? ratio,
    }) {
      return {
        'line_id': 1,
        'category': category,
        'label': category,
        'current_score': 13,
        'baseline_score': baseline,
        'ratio': ratio,
        'window': {
          'start': '2026-11-29T12:15:00Z',
          'end': '2026-11-29T12:30:00Z',
        },
        'calculated_at': '2026-11-29T12:30:00Z',
        'disclaimer': 'Not a passenger count.',
      };
    }

    test('Parses positive baseline demand', () {
      final result = DemandResult.fromJson(
        demandJson(category: 'BUSIER', baseline: 10.0, ratio: 1.3),
      );

      expect(result.category, DemandCategory.busier);
      expect(result.ratio, 1.3);
      expect(result.currentScore, 13);
    });

    test('Parses insufficient reference data', () {
      final result = DemandResult.fromJson(
        demandJson(category: 'INSUFFICIENT_DATA', baseline: null, ratio: null),
      );

      expect(result.category, DemandCategory.insufficientData);
      expect(result.baselineScore, isNull);
      expect(result.ratio, isNull);
    });

    test('Handles unknown category safely', () {
      expect(DemandCategory.fromApi('UNEXPECTED'), DemandCategory.unknown);
    });
  });

  group('Interaction event model', () {
    test('Serializes stop view event', () {
      final event = InteractionEvent.stopView(
        lineId: 1,
        stopId: 101,
        dwellSeconds: 4.2,
      );

      expect(event.toJson(), {
        'event_type': 'STOP_VIEW',
        'line_id': 1,
        'stop_id': 101,
        'dwell_seconds': 4.2,
      });
    });

    test('Allows stop view shorter than three seconds', () {
      final event = InteractionEvent.stopView(
        lineId: 1,
        stopId: 101,
        dwellSeconds: 2.9,
      );

      expect(event.toJson()['dwell_seconds'], 2.9);
    });

    test('Rejects negative dwell duration', () {
      expect(
        () =>
            InteractionEvent.stopView(lineId: 1, stopId: 101, dwellSeconds: -1),
        throwsArgumentError,
      );
    });

    test('Serializes line tracking without stop fields', () {
      final event = InteractionEvent.lineTracking(lineId: 1);

      expect(event.toJson(), {'event_type': 'LINE_TRACKING', 'line_id': 1});
    });
  });

  group('Event response model', () {
    test('Parses accepted event', () {
      final response = EventResponse.fromJson({
        'event_id': 5021,
        'status': 'ACCEPTED',
        'points': 1,
        'server_timestamp': '2026-11-29T12:30:00Z',
        'cooldown_until': '2026-11-29T12:45:00Z',
      });

      expect(response.isAccepted, isTrue);
      expect(response.points, 1);
      expect(response.cooldownUntil, isNotNull);
    });

    test('Parses suppressed cooldown response', () {
      final response = EventResponse.fromJson({
        'event_id': null,
        'status': 'SUPPRESSED_COOLDOWN',
        'points': 0,
        'server_timestamp': '2026-11-29T12:34:10Z',
        'retry_after_seconds': 650,
      });

      expect(response.isSuppressed, isTrue);
      expect(response.eventId, isNull);
      expect(response.points, 0);
      expect(response.retryAfterSeconds, 650);
    });

    test('Parses not eligible response', () {
      final response = EventResponse.fromJson({
        'event_id': 5022,
        'status': 'NOT_ELIGIBLE',
        'points': 0,
        'server_timestamp': '2026-11-29T12:35:00Z',
      });

      expect(response.status, EventStatus.notEligible);
      expect(response.eventId, 5022);
      expect(response.points, 0);
      expect(response.cooldownUntil, isNull);
      expect(response.retryAfterSeconds, isNull);
      expect(response.isAccepted, isFalse);
      expect(response.isSuppressed, isFalse);
    });
  });
}
