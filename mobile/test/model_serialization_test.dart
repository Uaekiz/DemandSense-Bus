import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/models/user.dart';
import 'package:demandsense_bus/models/bus_line.dart';
import 'package:demandsense_bus/models/bus_stop.dart';
import 'package:demandsense_bus/models/auth_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

void main() {
  const user = User(
    id: 1,
    email: 'demo@demandsense.local',
    displayName: 'Demo User',
    role: 'user',
  );

  const pilotStop = BusStop(
    id: 101,
    name: 'Mühendislik Fakültesi Durağı',
    sequence: 2,
  );

  const pilotLine = BusLine(
    id: 1,
    code: '19K',
    name: 'Kampüs / Merkez',
    stops: [pilotStop],
  );

  group('User serialization', () {
    test('Serializes user with API field names', () {
      expect(user.toJson(), {
        'id': 1,
        'email': 'demo@demandsense.local',
        'display_name': 'Demo User',
        'role': 'user',
      });
    });

    test('User survives JSON round trip', () {
      final encoded = jsonEncode(user.toJson());

      final decoded = jsonDecode(encoded) as Map<String, dynamic>;

      final restored = User.fromJson(decoded);

      expect(restored.id, user.id);
      expect(restored.email, user.email);
      expect(restored.displayName, user.displayName);
      expect(restored.role, user.role);
    });

    test('Preserves Turkish characters in display name', () {
      const original = User(
        id: 2,
        email: 'test@example.com',
        displayName: 'Çağrı Şahin',
        role: 'user',
      );

      final restored = User.fromJson(
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>,
      );

      expect(restored.displayName, 'Çağrı Şahin');
    });
  });

  group('BusStop serialization', () {
    test('Serializes stop with API field names', () {
      expect(pilotStop.toJson(), {
        'id': 101,
        'name': 'Mühendislik Fakültesi Durağı',
        'sequence': 2,
      });
    });

    test('Bus stop survives JSON round trip', () {
      final restored = BusStop.fromJson(
        jsonDecode(jsonEncode(pilotStop.toJson())) as Map<String, dynamic>,
      );

      expect(restored.id, pilotStop.id);
      expect(restored.name, pilotStop.name);
      expect(restored.sequence, pilotStop.sequence);
    });
  });

  group('BusLine serialization', () {
    test('Serializes line details and nested stops', () {
      final json = pilotLine.toJson();

      expect(json['id'], 1);
      expect(json['code'], '19K');
      expect(json['name'], 'Kampüs / Merkez');

      expect(json['stops'], [
        {'id': 101, 'name': 'Mühendislik Fakültesi Durağı', 'sequence': 2},
      ]);
    });

    test('Bus line survives JSON round trip', () {
      final restored = BusLine.fromJson(
        jsonDecode(jsonEncode(pilotLine.toJson())) as Map<String, dynamic>,
      );

      expect(restored.id, pilotLine.id);
      expect(restored.code, pilotLine.code);
      expect(restored.name, pilotLine.name);

      expect(restored.stops.length, 1);

      expect(restored.stops.single.id, 101);

      expect(restored.stops.single.name, pilotStop.name);

      expect(restored.stops.single.sequence, 2);
    });

    test('Parses line summary without stops', () {
      final line = BusLine.fromJson({
        'id': 1,
        'code': '19K',
        'name': 'Kampüs / Merkez',
      });

      expect(line.id, 1);
      expect(line.code, '19K');
      expect(line.stops, isEmpty);
    });

    test('Preserves nested stop order', () {
      final line = BusLine.fromJson({
        'id': 1,
        'code': '19K',
        'name': 'Kampüs / Merkez',
        'stops': [
          {'id': 100, 'name': 'Esentepe Kampüs Son Durak', 'sequence': 1},
          {'id': 101, 'name': 'Mühendislik Fakültesi Durağı', 'sequence': 2},
          {'id': 102, 'name': 'Serdivan Belediyesi', 'sequence': 3},
          {'id': 103, 'name': 'Kent Meydanı', 'sequence': 4},
          {'id': 104, 'name': 'Sakarya Park', 'sequence': 5},
        ],
      });

      final restored = BusLine.fromJson(
        jsonDecode(jsonEncode(line.toJson())) as Map<String, dynamic>,
      );

      expect(restored.stops.map((stop) => stop.id).toList(), [
        100,
        101,
        102,
        103,
        104,
      ]);

      expect(restored.stops.map((stop) => stop.name).toList(), [
        'Esentepe Kampüs Son Durak',
        'Mühendislik Fakültesi Durağı',
        'Serdivan Belediyesi',
        'Kent Meydanı',
        'Sakarya Park',
      ]);

      expect(restored.stops.map((stop) => stop.sequence).toList(), [
        1,
        2,
        3,
        4,
        5,
      ]);

      expect(restored.stops.map((stop) => stop.sequence).toList(), [
        1,
        2,
        3,
        4,
        5,
      ]);
    });
  });

  group('AuthResponse serialization', () {
    test('Parses nested authentication response', () {
      final response = AuthResponse.fromJson({
        'access_token': 'mock-access-token',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': user.toJson(),
      });

      expect(response.accessToken, 'mock-access-token');

      expect(response.tokenType, 'bearer');
      expect(response.expiresIn, 3600);
      expect(response.user.id, 1);
      expect(response.user.displayName, 'Demo User');
    });
  });

  group('Event API payload', () {
    test('Stop view contains only expected API fields', () {
      final event = InteractionEvent.stopView(
        lineId: 1,
        stopId: 101,
        dwellSeconds: 4.2,
      );

      final json = event.toJson();

      expect(json, {
        'event_type': 'STOP_VIEW',
        'line_id': 1,
        'stop_id': 101,
        'dwell_seconds': 4.2,
      });

      expect(json.containsKey('user_id'), isFalse);
      expect(json.containsKey('timestamp'), isFalse);
      expect(json.containsKey('points'), isFalse);
    });

    test('Tracking contains only expected API fields', () {
      final event = InteractionEvent.lineTracking(lineId: 1);

      final json = event.toJson();

      expect(json, {'event_type': 'LINE_TRACKING', 'line_id': 1});

      expect(json.containsKey('stop_id'), isFalse);
      expect(json.containsKey('dwell_seconds'), isFalse);
      expect(json.containsKey('user_id'), isFalse);
      expect(json.containsKey('timestamp'), isFalse);
      expect(json.containsKey('points'), isFalse);
    });

    test('Short viewing duration is preserved in payload', () {
      final event = InteractionEvent.stopView(
        lineId: 1,
        stopId: 101,
        dwellSeconds: 2.9,
      );

      final json =
          jsonDecode(jsonEncode(event.toJson())) as Map<String, dynamic>;

      expect(json['dwell_seconds'], 2.9);
    });
  });
}
