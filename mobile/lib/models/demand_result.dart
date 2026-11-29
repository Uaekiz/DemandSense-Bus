enum DemandCategory {
  quieter,
  normal,
  busier,
  insufficientData,
  unknown;

  static DemandCategory fromApi(String value) {
    switch (value) {
      case 'QUIETER':
        return DemandCategory.quieter;
      case 'NORMAL':
        return DemandCategory.normal;
      case 'BUSIER':
        return DemandCategory.busier;
      case 'INSUFFICIENT_DATA':
        return DemandCategory.insufficientData;
      default:
        return DemandCategory.unknown;
    }
  }

  String get displayText {
    switch (this) {
      case DemandCategory.quieter:
        return 'Normalden sakin';
      case DemandCategory.normal:
        return 'Normal';
      case DemandCategory.busier:
        return 'Normalden yoğun';
      case DemandCategory.insufficientData:
        return 'Yetersiz referans verisi';
      case DemandCategory.unknown:
        return 'Talep durumu bilinmiyor';
    }
  }
}

class DemandWindow {
  final DateTime start;
  final DateTime end;

  const DemandWindow({required this.start, required this.end});

  factory DemandWindow.fromJson(Map<String, dynamic> json) {
    return DemandWindow(
      start: DateTime.parse(json['start'] as String),
      end: DateTime.parse(json['end'] as String),
    );
  }
}

class DemandResult {
  final int lineId;
  final DemandCategory category;
  final String label;
  final int currentScore;
  final double? baselineScore;
  final double? ratio;
  final DemandWindow window;
  final DateTime calculatedAt;
  final String disclaimer;

  const DemandResult({
    required this.lineId,
    required this.category,
    required this.label,
    required this.currentScore,
    required this.baselineScore,
    required this.ratio,
    required this.window,
    required this.calculatedAt,
    required this.disclaimer,
  });

  factory DemandResult.fromJson(Map<String, dynamic> json) {
    return DemandResult(
      lineId: json['line_id'] as int,
      category: DemandCategory.fromApi(json['category'] as String),
      label: json['label'] as String,
      currentScore: json['current_score'] as int,
      baselineScore: (json['baseline_score'] as num?)?.toDouble(),
      ratio: (json['ratio'] as num?)?.toDouble(),
      window: DemandWindow.fromJson(json['window'] as Map<String, dynamic>),
      calculatedAt: DateTime.parse(json['calculated_at'] as String),
      disclaimer: json['disclaimer'] as String,
    );
  }
}
