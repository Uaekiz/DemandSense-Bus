class SearchNormalizer {
  SearchNormalizer._();

  static const Map<String, String> _characterMap = {
    'ç': 'c',
    'Ç': 'c',
    'ğ': 'g',
    'Ğ': 'g',
    'ı': 'i',
    'İ': 'i',
    'ö': 'o',
    'Ö': 'o',
    'ş': 's',
    'Ş': 's',
    'ü': 'u',
    'Ü': 'u',
  };

  static final RegExp _turkishCharacters = RegExp(r'[çÇğĞıİöÖşŞüÜ]');

  static final RegExp _multipleWhitespace = RegExp(r'\s+');

  static String normalize(String value) {
    return value
        .replaceAllMapped(
          _turkishCharacters,
          (match) => _characterMap[match.group(0)]!,
        )
        .toLowerCase()
        .replaceAll(_multipleWhitespace, ' ')
        .trim();
  }

  static bool matches({required String text, required String query}) {
    final normalizedQuery = normalize(query);

    if (normalizedQuery.isEmpty) {
      return true;
    }

    final normalizedText = normalize(text);

    return normalizedText.contains(normalizedQuery);
  }
}
