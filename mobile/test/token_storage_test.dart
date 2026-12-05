import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/storage/token_storage.dart';
import 'package:demandsense_bus/core/storage/secure_token_storage.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void runStorageTests(String name, TokenStorage Function() createStorage) {
    group(name, () {
      late TokenStorage storage;

      setUp(() async {
        storage = createStorage();

        await storage.clearToken();
      });

      test('Returns null when no token is stored', () async {
        expect(await storage.readToken(), isNull);
      });

      test('Saves and reads an access token', () async {
        await storage.saveToken('test-access-token');

        expect(await storage.readToken(), 'test-access-token');
      });

      test('Replaces an existing token', () async {
        await storage.saveToken('old-token');

        await storage.saveToken('new-token');

        expect(await storage.readToken(), 'new-token');
      });

      test('Clears a stored token', () async {
        await storage.saveToken('test-access-token');

        await storage.clearToken();

        expect(await storage.readToken(), isNull);
      });

      test('Clearing an empty storage is safe', () async {
        await storage.clearToken();

        await storage.clearToken();

        expect(await storage.readToken(), isNull);
      });

      test('Rejects an empty token', () async {
        await expectLater(storage.saveToken(''), throwsArgumentError);

        expect(await storage.readToken(), isNull);
      });

      test('Rejects a whitespace-only token', () async {
        await expectLater(storage.saveToken('   '), throwsArgumentError);

        expect(await storage.readToken(), isNull);
      });

      test('Preserves existing token after invalid save', () async {
        await storage.saveToken('valid-test-token');

        await expectLater(storage.saveToken(''), throwsArgumentError);

        expect(await storage.readToken(), 'valid-test-token');
      });
    });
  }

  runStorageTests('MemoryTokenStorage', MemoryTokenStorage.new);

  runStorageTests('SecureTokenStorage', () {
    FlutterSecureStorage.setMockInitialValues({});

    return SecureTokenStorage();
  });

  test('Secure storage preserves token across instances', () async {
    FlutterSecureStorage.setMockInitialValues({});

    final firstStorage = SecureTokenStorage();

    await firstStorage.saveToken('persistent-test-token');

    final secondStorage = SecureTokenStorage();

    expect(await secondStorage.readToken(), 'persistent-test-token');
  });

  test('Secure storage does not delete unrelated values', () async {
    FlutterSecureStorage.setMockInitialValues({
      'unrelated_key': 'unrelated_value',
    });

    final storage = SecureTokenStorage();

    await storage.saveToken('test-token');

    await storage.clearToken();

    const rawStorage = FlutterSecureStorage();

    expect(await storage.readToken(), isNull);

    expect(await rawStorage.read(key: 'unrelated_key'), 'unrelated_value');
  });

  test('Memory storage instances are independent', () async {
    final firstStorage = MemoryTokenStorage();
    final secondStorage = MemoryTokenStorage();

    await firstStorage.saveToken('first-token');

    expect(await firstStorage.readToken(), 'first-token');

    expect(await secondStorage.readToken(), isNull);
  });
}
