import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:demandsense_bus/core/storage/tracking_cooldown_storage.dart';

void main() {
  final deadline = DateTime.utc(2026, 12, 15, 12, 15);

  group('MemoryTrackingCooldownStorage', () {
    test('missing cooldown returns null', () async {
      final storage = MemoryTrackingCooldownStorage();

      expect(await storage.read(userId: 1, lineId: 1), isNull);
    });

    test('saved cooldown can be read', () async {
      final storage = MemoryTrackingCooldownStorage();

      await storage.save(userId: 1, lineId: 1, until: deadline);

      expect(await storage.read(userId: 1, lineId: 1), deadline);
    });

    test('cooldown is isolated by user', () async {
      final storage = MemoryTrackingCooldownStorage();

      await storage.save(userId: 1, lineId: 1, until: deadline);

      expect(await storage.read(userId: 2, lineId: 1), isNull);
    });

    test('cooldown is isolated by line', () async {
      final storage = MemoryTrackingCooldownStorage();

      await storage.save(userId: 1, lineId: 1, until: deadline);

      expect(await storage.read(userId: 1, lineId: 2), isNull);
    });

    test('new deadline replaces previous deadline', () async {
      final storage = MemoryTrackingCooldownStorage();

      final updatedDeadline = deadline.add(const Duration(minutes: 5));

      await storage.save(userId: 1, lineId: 1, until: deadline);

      await storage.save(userId: 1, lineId: 1, until: updatedDeadline);

      expect(await storage.read(userId: 1, lineId: 1), updatedDeadline);
    });
  });

  group('SecureTrackingCooldownStorage', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
    });

    test('missing cooldown returns null', () async {
      final storage = SecureTrackingCooldownStorage(namespace: 'test-api');

      expect(await storage.read(userId: 1, lineId: 1), isNull);
    });

    test('saved cooldown survives storage recreation', () async {
      final first = SecureTrackingCooldownStorage(namespace: 'test-api');

      await first.save(userId: 1, lineId: 1, until: deadline);

      final restored = SecureTrackingCooldownStorage(namespace: 'test-api');

      expect(await restored.read(userId: 1, lineId: 1), deadline);
    });

    test('cooldown is isolated by user', () async {
      final storage = SecureTrackingCooldownStorage(namespace: 'test-api');

      await storage.save(userId: 1, lineId: 1, until: deadline);

      expect(await storage.read(userId: 2, lineId: 1), isNull);
    });

    test('cooldown is isolated by line', () async {
      final storage = SecureTrackingCooldownStorage(namespace: 'test-api');

      await storage.save(userId: 1, lineId: 1, until: deadline);

      expect(await storage.read(userId: 1, lineId: 2), isNull);
    });

    test('cooldown is isolated by API environment', () async {
      final first = SecureTrackingCooldownStorage(namespace: 'first-api');

      final second = SecureTrackingCooldownStorage(namespace: 'second-api');

      await first.save(userId: 1, lineId: 1, until: deadline);

      expect(await second.read(userId: 1, lineId: 1), isNull);
    });

    test('invalid stored deadline returns null', () async {
      FlutterSecureStorage.setMockInitialValues({
        'demandsense_tracking:test-api:1:1': 'invalid-date',
      });

      final storage = SecureTrackingCooldownStorage(namespace: 'test-api');

      expect(await storage.read(userId: 1, lineId: 1), isNull);
    });
  });
}
