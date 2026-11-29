import '../models/demand_result.dart';

abstract class DemandService {
  Future<DemandResult> getDemand(int lineId);
}
