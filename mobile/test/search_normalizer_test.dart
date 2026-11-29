import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/utils/search_normalizer.dart';

void main() {
  group('Search normalization', () {
    test('Converts uppercase ASCII characters', () {
      expect(SearchNormalizer.normalize('19K MERKEZ'), '19k merkez');
    });

    test('Normalizes lowercase Turkish characters', () {
      expect(SearchNormalizer.normalize('çğıöşü'), 'cgiosu');
    });

    test('Normalizes uppercase Turkish characters', () {
      expect(SearchNormalizer.normalize('ÇĞİÖŞÜ'), 'cgiosu');
    });

    test('Handles dotted and dotless I', () {
      expect(SearchNormalizer.normalize('Iİıi'), 'iiii');
    });

    test('Removes leading and trailing whitespace', () {
      expect(SearchNormalizer.normalize('  Kampüs  '), 'kampus');
    });

    test('Collapses repeated whitespace', () {
      expect(
        SearchNormalizer.normalize('Mühendislik   Fakültesi\tDurağı'),
        'muhendislik fakultesi duragi',
      );
    });

    test('Preserves numbers and punctuation', () {
      expect(
        SearchNormalizer.normalize('19K Kampüs / Merkez'),
        '19k kampus / merkez',
      );
    });

    test('Handles empty input', () {
      expect(SearchNormalizer.normalize(''), '');
    });
  });

  group('Search matching', () {
    test('Matches Turkish text without diacritics', () {
      expect(
        SearchNormalizer.matches(text: '19K Kampüs / Merkez', query: 'kampus'),
        isTrue,
      );
    });

    test('Matches uppercase Turkish query', () {
      expect(
        SearchNormalizer.matches(text: '19K Kampüs / Merkez', query: 'KAMPÜS'),
        isTrue,
      );
    });

    test('Matches line code case-insensitively', () {
      expect(
        SearchNormalizer.matches(text: '19K Kampüs / Merkez', query: '19k'),
        isTrue,
      );
    });

    test('Matches dotted and dotless I', () {
      expect(
        SearchNormalizer.matches(text: 'Işık Mahallesi', query: 'isik'),
        isTrue,
      );
    });

    test('Matches multiword query', () {
      expect(
        SearchNormalizer.matches(
          text: 'Mühendislik Fakültesi Durağı',
          query: 'muhendislik   fakultesi',
        ),
        isTrue,
      );
    });

    test('Does not match unrelated query', () {
      expect(
        SearchNormalizer.matches(
          text: '19K Kampüs / Merkez',
          query: 'istanbul',
        ),
        isFalse,
      );
    });

    test('Empty query matches all text', () {
      expect(
        SearchNormalizer.matches(text: '19K Kampüs / Merkez', query: '   '),
        isTrue,
      );
    });
  });
}
