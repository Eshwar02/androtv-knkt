class TvDevice {
  const TvDevice({
    required this.name,
    required this.host,
    required this.port,
    this.serviceName,
  });

  /// User-visible name (may be a custom name saved on this phone).
  final String name;

  /// Original mDNS service name, which stays stable across IP changes.
  final String? serviceName;

  final String host;
  final int port;

  String get id => '$host:$port';

  /// Stable name used to recognise a TV that was paired before.
  String get identityName => serviceName ?? name;

  TvDevice copyWith({
    String? name,
    String? host,
    int? port,
    String? serviceName,
  }) =>
      TvDevice(
        name: name ?? this.name,
        host: host ?? this.host,
        port: port ?? this.port,
        serviceName: serviceName ?? this.serviceName,
      );
}
