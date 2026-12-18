import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/tv_device.dart';

/// Metadata for a TV that has been paired at least once.
///
/// The TLS credentials live in secure storage keyed by host. This record keeps
/// the stable mDNS name so a paired TV can be recognised again after its IP
/// address changes (DHCP) and reconnected without another pairing prompt.
class PairedTvRecord {
  const PairedTvRecord({
    required this.host,
    required this.serviceName,
    required this.displayName,
    required this.lastConnectedAt,
  });

  final String host;
  final String serviceName;
  final String displayName;
  final DateTime lastConnectedAt;

  Map<String, Object?> toJson() => {
        'host': host,
        'serviceName': serviceName,
        'displayName': displayName,
        'lastConnectedAt': lastConnectedAt.millisecondsSinceEpoch,
      };

  static PairedTvRecord? fromJson(Object? value) {
    if (value is! Map) return null;
    final host = value['host'];
    final serviceName = value['serviceName'];
    final displayName = value['displayName'];
    final last = value['lastConnectedAt'];
    if (host is! String || host.isEmpty) return null;
    return PairedTvRecord(
      host: host,
      serviceName: serviceName is String && serviceName.trim().isNotEmpty
          ? serviceName.trim()
          : host,
      displayName: displayName is String && displayName.trim().isNotEmpty
          ? displayName.trim()
          : (serviceName is String ? serviceName.trim() : host),
      lastConnectedAt: last is int
          ? DateTime.fromMillisecondsSinceEpoch(last)
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  PairedTvRecord copyWith({
    String? host,
    String? serviceName,
    String? displayName,
    DateTime? lastConnectedAt,
  }) =>
      PairedTvRecord(
        host: host ?? this.host,
        serviceName: serviceName ?? this.serviceName,
        displayName: displayName ?? this.displayName,
        lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
      );

  TvDevice toDevice({int port = 6466}) => TvDevice(
        name: displayName,
        host: host,
        port: port,
        serviceName: serviceName,
      );
}

class PairedTvStore {
  const PairedTvStore._();

  static const _key = 'tv.pairedDevices';

  static Future<List<PairedTvRecord>> load() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(PairedTvRecord.fromJson)
          .whereType<PairedTvRecord>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _save(List<PairedTvRecord> records) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _key,
      jsonEncode(records.map((record) => record.toJson()).toList()),
    );
  }

  static bool _sameService(PairedTvRecord record, TvDevice device) {
    final wanted = device.identityName.trim().toLowerCase();
    if (wanted.isEmpty) return false;
    return record.serviceName.trim().toLowerCase() == wanted;
  }

  /// Finds a paired record matching [device] by current host or stable name.
  static Future<PairedTvRecord?> findMatch(TvDevice device) async {
    final records = await load();
    for (final record in records) {
      if (record.host == device.host) return record;
    }
    for (final record in records) {
      if (_sameService(record, device)) return record;
    }
    return null;
  }

  /// Saves/refreshes a paired TV after a successful connection.
  static Future<void> remember(TvDevice device, {DateTime? now}) async {
    final stamp = now ?? DateTime.now();
    final serviceName = device.identityName.trim().isEmpty
        ? device.host
        : device.identityName.trim();
    final displayName =
        device.name.trim().isEmpty ? serviceName : device.name.trim();
    final entry = PairedTvRecord(
      host: device.host,
      serviceName: serviceName,
      displayName: displayName,
      lastConnectedAt: stamp,
    );
    final records = (await load()).where((record) {
      return record.host != device.host &&
          record.serviceName.trim().toLowerCase() != serviceName.toLowerCase();
    }).toList();
    records.add(entry);
    await _save(records);
  }

  /// Updates the stored host (and optionally name) after an IP change.
  static Future<void> updateHost(String oldHost, TvDevice device) async {
    final records = await load();
    final updated = <PairedTvRecord>[];
    for (final record in records) {
      if (record.host == oldHost) {
        updated.add(
          record.copyWith(
            host: device.host,
            serviceName: device.identityName,
            displayName: device.name,
          ),
        );
      } else if (record.serviceName.trim().toLowerCase() ==
              device.identityName.trim().toLowerCase() &&
          record.host != device.host) {
        updated.add(
          record.copyWith(
            host: device.host,
            serviceName: device.identityName,
            displayName: device.name,
          ),
        );
      } else {
        updated.add(record);
      }
    }
    await _save(updated);
  }

  /// Updates the user-visible display name of a paired TV.
  static Future<void> rename(TvDevice device, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final records = await load();
    var changed = false;
    final updated = [
      for (final record in records)
        if (record.host == device.host ||
            record.serviceName.trim().toLowerCase() ==
                device.identityName.trim().toLowerCase())
          (() {
            changed = true;
            return record.copyWith(displayName: trimmed);
          })()
        else
          record,
    ];
    if (changed) await _save(updated);
  }

  /// The most recently connected paired TV, if any.
  static Future<PairedTvRecord?> mostRecent() async {
    final records = await load();
    if (records.isEmpty) return null;
    records.sort(
      (first, second) => second.lastConnectedAt.compareTo(
        first.lastConnectedAt,
      ),
    );
    return records.first;
  }
}
