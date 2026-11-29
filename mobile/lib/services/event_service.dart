import '../models/event_response.dart';
import '../models/interaction_event.dart';

abstract class EventService {
  Future<EventResponse> submitEvent(InteractionEvent event);
}
