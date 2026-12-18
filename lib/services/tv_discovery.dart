import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

import '../models/tv_device.dart';

class TvDiscovery {
  static const _serviceType = '_androidtvremote2._tcp.local';
  static const _networkChannel = MethodChannel('tvremote/network');

  Future<List<TvDevice>> discover({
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

      final devices = <String, TvDevice>{};
      for (final serviceName in serviceNames) {
        final services = await client
            .lookup<SrvResourceRecord>(
              ResourceRecordQuery.service(serviceName),
            )
            .toList()
            .timeout(const Duration(seconds: 2), onTimeout: () => []);

        for (final service in services) {
          final addresses = await _resolveAddresses(client, service.target);
          final baseName = _serviceName(serviceName);
          for (final address in addresses) {
            final device = TvDevice(
              name: baseName,
              serviceName: baseName,
              host: address.address,
              port: service.port,
            );
            devices[device.id] = device;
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

  static Future<List<InternetAddress>> _resolveAddresses(
    MDnsClient client,
    String target,
  ) async {
    final addresses = <InternetAddress>[];
    try {
      final ipv4 = await client
          .lookup<IPAddressResourceRecord>(
            ResourceRecordQuery.addressIPv4(target),
          )
          .toList()
          .timeout(const Duration(seconds: 2), onTimeout: () => []);
      addresses.addAll(ipv4.map((record) => record.address));
    } catch (_) {
      // Fall through to IPv6 lookup below.
    }
    if (addresses.isEmpty) {
      try {
        final ipv6 = await client
            .lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv6(target),
            )
            .toList()
            .timeout(const Duration(seconds: 2), onTimeout: () => []);
        addresses.addAll(
          ipv6
              .map((record) => record.address)
              .where((address) => !address.isLoopback && !address.isLinkLocal),
        );
      } catch (_) {
        // No usable address records.
      }
    }
    return addresses;
  }

  static String _serviceName(String domainName) {
    var name = domainName;
    while (name.endsWith('.')) {
      name = name.substring(0, name.length - 1);
    }
    final suffix = '.$_serviceType';
    if (name.toLowerCase().endsWith(suffix.toLowerCase())) {
      name = name.substring(0, name.length - suffix.length);
    }
    return name;
  }
}
