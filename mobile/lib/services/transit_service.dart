import '../models/bus_line.dart';

abstract class TransitService {
  Future<List<BusLine>> getLines();

  Future<BusLine> getLineDetail(int lineId);
}
