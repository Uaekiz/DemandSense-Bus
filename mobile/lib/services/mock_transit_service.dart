import '../core/network/api_exception.dart';
import '../models/bus_line.dart';
import 'auth_service.dart';
import 'transit_service.dart';

class MockTransitService implements TransitService {
  final AuthService authService;

  MockTransitService({required this.authService});

  static const Map<String, dynamic> _pilotLine = {
    'id': 1,
    'code': '19K',
    'name': 'Kampüs / Merkez',
  };

  static const Map<String, dynamic> _pilotLineDetail = {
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
  };

  @override
  Future<List<BusLine>> getLines() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));

    await authService.getCurrentUser();

    return [BusLine.fromJson(_pilotLine)];
  }

  @override
  Future<BusLine> getLineDetail(int lineId) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));

    await authService.getCurrentUser();

    if (lineId != _pilotLine['id']) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Bus line not found.',
        statusCode: 404,
      );
    }

    return BusLine.fromJson(_pilotLineDetail);
  }
}
