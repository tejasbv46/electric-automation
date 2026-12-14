import 'network_service_stub.dart'
    if (dart.library.io) 'network_service_io.dart';

class NetworkService {
  /// Returns the device's local IPv4 /24 subnet prefix (e.g., "192.168.1"),
  /// or null if unavailable (e.g. on web).
  static Future<String?> getLocalSubnet() => getLocalSubnetImpl();
}
