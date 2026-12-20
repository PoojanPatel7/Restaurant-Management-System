import 'dart:io';

Future<List<String>> listLocalIpv4Addresses() async {
  final candidates = <String>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address.trim();
        if (ip.isEmpty || ip.startsWith('127.') || ip.startsWith('169.254.')) {
          continue;
        }
        if (!candidates.contains(ip)) {
          candidates.add(ip);
        }
      }
    }
  } catch (_) {
    // Ignore interface enumeration failures gracefully.
  }
  return candidates;
}
