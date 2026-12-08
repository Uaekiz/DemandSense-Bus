import '../core/network/api_exception.dart';

abstract interface class SessionInvalidationSource {
  Stream<ApiException> get sessionInvalidations;
}
