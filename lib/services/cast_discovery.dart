import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

class CastDevice {
  const CastDevice({
    required this.name,
    required this.host,
    required this.port,
    required this.id,
    this.model,
  });

  final String name;
  final String host;
  final int port;
  final String id;
  final String? model;

  String get key => '$host:$port';
}

/// Discovers Google Cast / Chromecast built-in devices via mDNS.
class CastDiscovery {
  static const _serviceType = '_googlecast._tcp.local';
  static const _networkChannel = MethodChannel('tvremote/network');

  Future<List<CastDevice>> discover({
    Duration scanDuration = const Duration(seconds: 4),
  }) async {
    final client = MDnsClient();
    var multicastLockAcquired = false;

    try {
      if (Platform.isAndroid) {
        await _networkChannel.invokeMethod<void>('acquireMulticastLock');
        multicastLockAcquired = true;
      }
      await client.start();

      final serviceNames = <String>{};
      final subscription = client
          .lookup<PtrResourceRecord>(
            ResourceRecordQuery.serverPointer(_serviceType),
          )
          .listen((record) => serviceNames.add(record.domainName));
      await Future<void>.delayed(scanDuration);
      await subscription.cancel();

      final devices = <String, CastDevice>{};
      for (final serviceName in serviceNames) {
        final services = await client
            .lookup<SrvResourceRecord>(
              ResourceRecordQuery.service(serviceName),
            )
            .toList()
            .timeout(const Duration(seconds: 2), onTimeout: () => []);

        final txtRecords = await client
            .lookup<TxtResourceRecord>(
              ResourceRecordQuery.text(serviceName),
            )
            .toList()
            .timeout(const Duration(seconds: 2), onTimeout: () => []);
        final txt = _parseTxt(txtRecords.map((record) => record.text));

        for (final service in services) {
          final addresses = await client
              .lookup<IPAddressResourceRecord>(
                ResourceRecordQuery.addressIPv4(service.target),
              )
              .toList()
              .timeout(const Duration(seconds: 2), onTimeout: () => []);

          for (final address in addresses) {
            final fallbackName = serviceName.replaceAll('.$_serviceType', '');
            final host = address.address.address;
            final device = CastDevice(
              name: txt['fn'] ?? fallbackName,
              host: host,
              port: service.port,
              id: txt['id'] ?? '$host:${service.port}',
              model: txt['md'],
            );
            devices[device.key] = device;
          }
        }
      }

      return devices.values.toList()
        ..sort((first, second) => first.name.compareTo(second.name));
    } finally {
      client.stop();
      if (multicastLockAcquired) {
        await _networkChannel.invokeMethod<void>('releaseMulticastLock');
      }
    }
  }

  static Map<String, String> _parseTxt(Iterable<String> records) {
    final values = <String, String>{};
    for (final record in records) {
      for (final line in record.split('\n')) {
        final separator = line.indexOf('=');
        if (separator <= 0) continue;
        values[line.substring(0, separator).trim()] = line
            .substring(separator + 1)
            .trim();
      }
    }
    return values;
  }
}
