import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/tv_device.dart';
import '../services/google_tv_remote_client.dart';
import '../ui/haptics.dart';
import '../ui/remote_surface.dart';
import '../ui/remote_panels.dart';

class TvProfile {
  const TvProfile({
    this.iconIndex = 0,
    this.type = 'Android TV',
    this.brand = '',
  });

  static const defaultIcon = Icons.tv_rounded;
  static const icons = [
    (defaultIcon, 'TV'),
    (Icons.smart_display_rounded, 'Smart display'),
    (Icons.live_tv_rounded, 'Antenna TV'),
    (Icons.movie_rounded, 'Cinema'),
    (Icons.sports_esports_rounded, 'Gaming'),
    (Icons.weekend_rounded, 'Living room'),
    (Icons.bed_rounded, 'Bedroom'),
    (Icons.desktop_windows_rounded, 'Monitor'),
  ];

  final int iconIndex;
  final String type;
  final String brand;

  IconData get icon => icons[iconIndex].$1;

  static String _key(TvDevice device) =>
      'tv.profile.${Uri.encodeComponent((device.serviceName ?? device.host).toLowerCase())}';

  static Future<TvProfile> load(TvDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    final values = prefs.getStringList(_key(device));
    if (values == null || values.length != 3) return const TvProfile();
    final index = int.tryParse(values[0]) ?? 0;
    return TvProfile(
      iconIndex: index.clamp(0, icons.length - 1),
      type: values[1],
      brand: values[2],
    );
  }

  Future<void> save(TvDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(device), ['$iconIndex', type, brand]);
  }
}

typedef TvSettingsResult = ({String name, TvProfile profile, bool activate});

class TvSettingsScreen extends StatefulWidget {
  const TvSettingsScreen({
    required this.device,
    required this.profile,
    required this.active,
    super.key,
  });

  final TvDevice device;
  final TvProfile profile;
  final bool active;

  @override
  State<TvSettingsScreen> createState() => _TvSettingsScreenState();
}

class _TvSettingsScreenState extends State<TvSettingsScreen> {
  static const _types = [
    'Android TV',
    'Google TV',
    'Fire TV',
    'Roku TV',
    'Samsung Tizen',
    'LG webOS',
    'VIDAA',
    'Vizio SmartCast',
    'Apple TV',
    'Other',
  ];

  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.device.name);
  late int _icon = widget.profile.iconIndex;
  late String _type = widget.profile.type;
  late String _brand = widget.profile.brand;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save({bool activate = false}) {
    if (!_form.currentState!.validate()) return;
    Navigator.pop<TvSettingsResult>(
      context,
      (
        name: _name.text.trim(),
        profile: TvProfile(iconIndex: _icon, type: _type, brand: _brand),
        activate: activate,
      ),
    );
  }

  Future<void> _selectBrand() async {
    final brand = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _BrandSheet(current: _brand),
    );
    if (mounted && brand != null) setState(() => _brand = brand);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      appBar: AppBar(title: const Text('TV settings')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                RemoteSurface(
                  padding: const EdgeInsets.all(18),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(TvProfile.icons[_icon].$1,
                                size: 30, color: theme.colorScheme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(widget.device.name,
                                      style: theme.textTheme.titleLarge),
                                  Text(widget.active
                                      ? 'Active TV · ${widget.device.host}'
                                      : widget.device.host),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _name,
                          maxLength: 32,
                          textCapitalization: TextCapitalization.words,
                          decoration: _fieldDecoration(
                              context, 'TV name', Icons.edit_outlined),
                          validator: (value) => (value?.trim().isEmpty ?? true)
                              ? 'Enter a name for this TV.'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        Text('TV icon', style: theme.textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < TvProfile.icons.length; i++)
                              Semantics(
                                selected: _icon == i,
                                child: SizedBox.square(
                                  dimension: 44,
                                  child: RemoteButton(
                                    label: TvProfile.icons[i].$2,
                                    radius: 14,
                                    flat: _icon != i,
                                    color: theme.colorScheme.primaryContainer,
                                    onPressed: () => setState(() => _icon = i),
                                    child:
                                        Icon(TvProfile.icons[i].$1, size: 20),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        DropdownButtonFormField<String>(
                          initialValue: _type,
                          decoration: _fieldDecoration(
                              context, 'TV type', Icons.devices_outlined),
                          items: [
                            for (final type in {..._types, _type})
                              DropdownMenuItem(value: type, child: Text(type)),
                          ],
                          onChanged: (value) {
                            if (value != null) setState(() => _type = value);
                          },
                        ),
                        const SizedBox(height: 12),
                        RemoteButton(
                          label: 'Select TV brand',
                          onPressed: _selectBrand,
                          radius: 18,
                          child: ListTile(
                            leading: const Icon(Icons.storefront_outlined),
                            title: const Text('TV brand'),
                            subtitle: Text(
                                _brand.isEmpty ? 'Choose a brand' : _brand),
                            trailing: const Icon(Icons.chevron_right_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                RemoteButton(
                  label: 'Save TV settings',
                  color: theme.colorScheme.primaryContainer,
                  onPressed: () => _save(),
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Save'),
                  ),
                ),
                if (!widget.active) ...[
                  const SizedBox(height: 10),
                  RemoteButton(
                    label: 'Save and use this TV',
                    onPressed: () => _save(activate: true),
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Save and use this TV'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RenameTvDialog extends StatefulWidget {
  const RenameTvDialog({required this.initialName, super.key});

  final String initialName;

  @override
  State<RenameTvDialog> createState() => _RenameTvDialogState();
}

class _RenameTvDialogState extends State<RenameTvDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _name.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: RemoteSurface(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Rename TV', style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 32,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  decoration:
                      _fieldDecoration(context, 'TV name', Icons.edit_outlined),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Enter a name for this TV.'
                      : null,
                  onFieldSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    RemoteButton(
                      label: 'Cancel',
                      flat: true,
                      onPressed: () => Navigator.pop(context),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Cancel'),
                      ),
                    ),
                    RemoteButton(
                      label: 'Save',
                      color: theme.colorScheme.primaryContainer,
                      onPressed: _save,
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Save'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(
    BuildContext context, String label, IconData icon) {
  final colors = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon),
    filled: true,
    fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.65),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.outlineVariant),
    ),
  );
}

class TvPickerSheet extends StatefulWidget {
  const TvPickerSheet({
    required this.initialDevices,
    required this.loadSaved,
    required this.discover,
    required this.searchOnOpen,
    required this.activeHost,
    required this.clientFor,
    required this.iconFor,
    super.key,
  });

  final List<TvDevice> initialDevices;
  final Future<List<TvDevice>> Function() loadSaved;
  final Future<List<TvDevice>> Function() discover;
  final bool searchOnOpen;
  final String? activeHost;
  final GoogleTvRemoteClient? Function(String host) clientFor;
  final IconData Function(String host) iconFor;

  @override
  State<TvPickerSheet> createState() => _TvPickerSheetState();
}

class _TvPickerSheetState extends State<TvPickerSheet> {
  final _devices = <String, TvDevice>{};
  final _saved = <String>{};
  bool _searching = false;
  bool _searchFailed = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    for (final device in widget.initialDevices) {
      _devices[device.host] = device;
    }
    unawaited(_loadSaved());
    if (widget.searchOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_search());
      });
    }
  }

  Future<void> _loadSaved() async {
    try {
      final saved = await widget.loadSaved();
      if (!mounted) return;
      setState(() {
        for (final device in saved) {
          _saved.add(device.host);
          _devices.putIfAbsent(device.host, () => device);
        }
      });
    } catch (_) {
      // Network discovery can still find TVs when saved data is unavailable.
    }
  }

  Future<void> _search() async {
    if (_searching || !mounted) return;
    setState(() {
      _searching = true;
      _searchFailed = false;
    });
    try {
      final found = await widget.discover();
      if (!mounted) return;
      setState(() {
        final hosts = {for (final tv in found) tv.host};
        _devices.removeWhere((host, _) =>
            !hosts.contains(host) &&
            !_saved.contains(host) &&
            widget.clientFor(host) == null);
        for (final device in found) {
          _devices[device.host] = device;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _searchFailed = true);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _query.trim().toLowerCase();
    final visibleDevices = _devices.values
        .where((device) =>
            device.name.toLowerCase().contains(query) ||
            device.host.contains(query))
        .toList();
    return _PickerSheet(
      title: 'Choose a TV',
      headerAction: IconButton(
        tooltip: 'Search for TVs',
        onPressed: _searching
            ? null
            : () {
                Haptics.tap();
                unawaited(_search());
              },
        icon: const Icon(Icons.refresh_rounded),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration:
                _fieldDecoration(context, 'Search TVs', Icons.search_rounded),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 10),
          if (_searching) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            const Text('Searching for TVs on your Wi-Fi…'),
          ] else if (_searchFailed)
            const Text('TV search failed. Tap refresh to try again.')
          else if (_devices.isEmpty)
            const Text('No TVs found. Check that your TV is on the same Wi-Fi.')
          else if (visibleDevices.isEmpty)
            const Text('No TVs match your search.'),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: visibleDevices.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final device = visibleDevices[index];
                final client = widget.clientFor(device.host);
                return StreamBuilder<RemoteConnectionState>(
                  stream: client?.connectionStream,
                  builder: (context, snapshot) {
                    final connected = client?.isConnected ?? false;
                    final active = device.host == widget.activeHost;
                    return RemoteButton(
                      label: connected
                          ? 'Settings for ${device.name}'
                          : 'Connect to ${device.name}',
                      radius: 16,
                      color: active ? theme.colorScheme.primaryContainer : null,
                      onPressed: () => Navigator.pop(context, device),
                      child: ListTile(
                        leading: Icon(widget.iconFor(device.host)),
                        title: Text(
                          device.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(connected
                            ? (active ? 'Connected · active TV' : 'Connected')
                            : _saved.contains(device.host)
                                ? 'Paired'
                                : 'Available'),
                        trailing: IconButton(
                          tooltip: connected
                              ? 'Settings for ${device.name}'
                              : 'Connect to ${device.name}',
                          onPressed: () => Navigator.pop(context, device),
                          icon: Icon(connected
                              ? Icons.settings_outlined
                              : Icons.add_link_rounded),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandSheet extends StatefulWidget {
  const _BrandSheet({required this.current});
  final String current;

  @override
  State<_BrandSheet> createState() => _BrandSheetState();
}

class _BrandSheetState extends State<_BrandSheet> {
  static const _brands = [
    'Acer',
    'Akai',
    'Aiwa',
    'Amazon',
    'Apple',
    'Asus',
    'Bajaj',
    'Beko',
    'Blaupunkt',
    'Bosch',
    'BPL',
    'Bush',
    'Changhong',
    'Coocaa',
    'Croma',
    'Daewoo',
    'Daiwa',
    'Dany',
    'Dexp',
    'Dick Smith',
    'Durabrand',
    'EKO',
    'Element',
    'Emerson',
    'Ferguson',
    'FFalcon',
    'Finlux',
    'Fire TV',
    'Funai',
    'Furrion',
    'Gionee',
    'Google',
    'Grundig',
    'Haier',
    'Hisense',
    'Hitachi',
    'Hyundai',
    'iFFALCON',
    'Infinix',
    'Insignia',
    'Intex',
    'JVC',
    'Kogan',
    'Konka',
    'KTC',
    'Lava',
    'Lenovo',
    'LeEco',
    'LG',
    'Lloyd',
    'Loewe',
    'Lumio',
    'Magnavox',
    'MarQ',
    'Maxent',
    'Medion',
    'Metz',
    'Micromax',
    'Mitashi',
    'Mitsubishi',
    'Motorola',
    'NEC',
    'Nextbase',
    'Nokia',
    'Nordmende',
    'Nothing',
    'NVIDIA',
    'Onida',
    'OnePlus',
    'onn.',
    'Oppo',
    'Orion',
    'Panasonic',
    'Philco',
    'Philips',
    'Pioneer',
    'Polaroid',
    'Polytron',
    'Proscan',
    'RCA',
    'Realme',
    'Redmi',
    'Roku',
    'Samsung',
    'Sansui',
    'Sanyo',
    'Sceptre',
    'Seiki',
    'Sharp',
    'Sinotec',
    'Skyworth',
    'Sonique',
    'Sony',
    'Spectre',
    'SunBriteTV',
    'Supersonic',
    'Sylvania',
    'TCL',
    'TechniSat',
    'Techwood',
    'Telefunken',
    'Thomson',
    'Toshiba',
    'Trevi',
    'TTEC',
    'Vankyo',
    'Vestel',
    'Videocon',
    'ViewSonic',
    'Vizio',
    'Vu',
    'Walton',
    'Westinghouse',
    'Xiaomi',
    'Yamaha',
    'Yasin',
    'Zenith',
  ];
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim();
    final brands = {
      ..._brands,
      if (widget.current.isNotEmpty) widget.current,
    }
        .where((brand) => brand.toLowerCase().contains(query.toLowerCase()))
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final custom = query.isNotEmpty &&
        !brands.any((brand) => brand.toLowerCase() == query.toLowerCase());
    return _PickerSheet(
      title: 'TV brand',
      child: Column(
        children: [
          TextField(
            maxLength: 48,
            decoration: _fieldDecoration(
                    context, 'Search TV brands', Icons.search_rounded)
                .copyWith(counterText: ''),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: brands.length + (custom ? 1 : 0),
              itemBuilder: (context, index) {
                final isCustom = custom && index == brands.length;
                final brand = isCustom ? query : brands[index];
                return ListTile(
                  title: Text(isCustom ? 'Use “$brand”' : brand),
                  trailing: brand == widget.current
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () {
                    Haptics.tap();
                    Navigator.pop(context, brand);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerSheet extends StatelessWidget {
  const _PickerSheet(
      {required this.title, required this.child, this.headerAction});

  final String title;
  final Widget child;
  final Widget? headerAction;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: RemoteSurface(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          child: SizedBox(
            height: (media.viewInsets.bottom == 0
                    ? media.size.height * 0.66
                    : media.size.height -
                        media.viewInsets.bottom -
                        media.padding.top -
                        16)
                .clamp(0.0, 530.0),
            child: Column(
              children: [
                Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outline,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: Text(title,
                            style: Theme.of(context).textTheme.titleLarge)),
                    if (headerAction != null) headerAction!,
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
