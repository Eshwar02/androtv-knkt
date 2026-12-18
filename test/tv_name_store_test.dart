import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvremote/models/tv_device.dart';
import 'package:tvremote/services/tv_name_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stores, resolves and falls back on custom TV names', () async {
    SharedPreferences.setMockInitialValues({});
    const livingRoom = TvDevice(
      name: 'Android TV',
      host: '192.168.1.24',
      port: 6467,
    );
    const bedroom = TvDevice(
      name: 'Chromecast',
      host: '192.168.1.25',
      port: 6467,
    );

    await TvNameStore.save(livingRoom, '  Living room TV  ');

    expect(await TvNameStore.read(livingRoom.host), 'Living room TV');
    expect(await TvNameStore.resolveName(livingRoom.host, 'Android TV'),
        'Living room TV');
    expect(await TvNameStore.resolveName(bedroom.host, 'Chromecast'),
        'Chromecast');

    final resolved = await TvNameStore.resolveAll([livingRoom, bedroom]);
    expect(resolved.map((device) => device.name), [
      'Living room TV',
      'Chromecast',
    ]);
    expect(resolved.first.host, livingRoom.host);
    expect(resolved.first.port, livingRoom.port);
  });
}
