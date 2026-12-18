import 'package:shared_preferences/shared_preferences.dart';

import '../models/tv_device.dart';

/// Stores user-chosen TV names on this phone, keyed by the TV's host.
class TvNameStore {
  const TvNameStore._();

  static String _key(String host) => 'tv.name.${Uri.encodeComponent(host)}';

  static Future<String?> read(String host) async {
    final preferences = await SharedPreferences.getInstance();
    final name = preferences.getString(_key(host))?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  static Future<String> resolveName(String host, String fallback) async {
    final custom = await read(host);
    return custom ?? fallback;
  }

  static Future<void> save(TvDevice device, String name) async {
    final preferences = await SharedPreferences.getInstance();
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      await preferences.remove(_key(device.host));
    } else {
      await preferences.setString(_key(device.host), trimmed);
    }
  }

  /// Moves a saved custom name when a paired TV gets a new IP address.
  static Future<void> move(String fromHost, String toHost) async {
    if (fromHost == toHost) return;
    final preferences = await SharedPreferences.getInstance();
    final oldKey = _key(fromHost);
    final newKey = _key(toHost);
    final name = preferences.getString(oldKey)?.trim();
    if (name == null || name.isEmpty) return;
    if ((preferences.getString(newKey) ?? '').trim().isEmpty) {
      await preferences.setString(newKey, name);
    }
    await preferences.remove(oldKey);
  }

  static Future<List<TvDevice>> resolveAll(List<TvDevice> devices) async {
    if (devices.isEmpty) return devices;
    final preferences = await SharedPreferences.getInstance();
    return [
      for (final device in devices)
        if ((preferences.getString(_key(device.host)) ?? '').trim().isNotEmpty)
          device.copyWith(
            name: preferences.getString(_key(device.host))!.trim(),
          )
        else
          device,
    ];
  }
}
