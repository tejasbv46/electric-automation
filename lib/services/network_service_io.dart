import 'dart:io';

Future<String?> getLocalSubnetImpl() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (ip.startsWith('192.168.') ||
            ip.startsWith('10.') ||
            ip.startsWith('172.')) {
          final parts = ip.split('.');
          if (parts.length == 4) {
            parts.removeLast();
            return parts.join('.');
          }
        }
      }
    }
  } catch (_) {}
  return null;
}
