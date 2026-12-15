import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class TrackingCooldownStorage {
  Future<DateTime?> read({required int userId, required int lineId});

  Future<void> save({
    required int userId,
    required int lineId,
    required DateTime until,
  });
}

class MemoryTrackingCooldownStorage implements TrackingCooldownStorage {
  final Map<String, DateTime> _values = {};

  String _key(int userId, int lineId) => '$userId:$lineId';

  @override
  Future<DateTime?> read({required int userId, required int lineId}) async {
    return _values[_key(userId, lineId)];
  }

  @override
  Future<void> save({
    required int userId,
    required int lineId,
    required DateTime until,
  }) async {
    _values[_key(userId, lineId)] = until.toUtc();
  }
}

class SecureTrackingCooldownStorage implements TrackingCooldownStorage {
  final FlutterSecureStorage _storage;
  final String _namespace;

  SecureTrackingCooldownStorage({
    required this._namespace,
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? const FlutterSecureStorage();

  String _key(int userId, int lineId) {
    return 'demandsense_tracking:$_namespace:$userId:$lineId';
  }

  @override
  Future<DateTime?> read({required int userId, required int lineId}) async {
    final value = await _storage.read(key: _key(userId, lineId));

    return value == null ? null : DateTime.tryParse(value)?.toUtc();
  }

  @override
  Future<void> save({
    required int userId,
    required int lineId,
    required DateTime until,
  }) async {
    await _storage.write(
      key: _key(userId, lineId),
      value: until.toUtc().toIso8601String(),
    );
  }
}
