String simulationTimestamp(DateTime time) {
  final iso = time.toIso8601String().replaceFirst('T', ' ');
  if (time.isUtc) return '${iso.substring(0, iso.length - 1)} UTC';
  return '$iso (saat dilimi belirtilmemiş)';
}
