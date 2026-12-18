import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvremote/models/tv_device.dart';
import 'package:tvremote/services/paired_tv_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('matches paired TVs by stable mDNS name and moves host on DHCP change',
      () async {
    SharedPreferences.setMockInitialValues({});
    const original = TvDevice(
      name: 'Android TV',
      host: '192.168.1.10',
      port: 6467,
      serviceName: 'moto',
    );
    await PairedTvStore.remember(
      original,
      now: DateTime.fromMillisecondsSinceEpoch(1000),
    );

    const moved = TvDevice(
      name: 'moto',
      host: '192.168.1.44',
      port: 6467,
      serviceName: 'moto',
    );
    final match = await PairedTvStore.findMatch(moved);
    expect(match, isNotNull);
    expect(match!.host, '192.168.1.10');
    expect(match.serviceName, 'moto');

    await PairedTvStore.updateHost(match.host, moved);
    final records = await PairedTvStore.load();
    expect(records, hasLength(1));
    expect(records.single.host, '192.168.1.44');
    expect(records.single.serviceName, 'moto');

    await PairedTvStore.rename(moved, 'Living room');
    final renamed = await PairedTvStore.findMatch(moved);
    expect(renamed!.displayName, 'Living room');
    expect(renamed.toDevice().name, 'Living room');
    expect(renamed.toDevice().port, 6466);

    expect((await PairedTvStore.mostRecent())!.host, '192.168.1.44');
  });

  test('keeps the most recently connected TV first', () async {
    SharedPreferences.setMockInitialValues({});
    const older = TvDevice(
      name: 'Bedroom',
      host: '192.168.1.20',
      port: 6466,
      serviceName: 'bedroom',
    );
    const newer = TvDevice(
      name: 'Living room',
      host: '192.168.1.21',
      port: 6466,
      serviceName: 'living',
    );
    await PairedTvStore.remember(
      older,
      now: DateTime.fromMillisecondsSinceEpoch(1000),
    );
    await PairedTvStore.remember(
      newer,
      now: DateTime.fromMillisecondsSinceEpoch(2000),
    );

    final recent = await PairedTvStore.mostRecent();
    expect(recent!.host, '192.168.1.21');
    expect(await PairedTvStore.findMatch(older), isNotNull);
  });
}
