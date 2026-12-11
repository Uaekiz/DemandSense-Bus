import 'auth_service.dart';
import 'transit_service.dart';
import 'event_service.dart';
import 'demand_service.dart';

class AppServices {
  final AuthService auth;
  final TransitService transit;
  final EventService events;
  final DemandService demand;

  final void Function()? _onDispose;

  const AppServices({
    required this.auth,
    required this.transit,
    required this.events,
    required this.demand,
    this._onDispose,
  });

  void dispose() {
    _onDispose?.call();
  }
}
