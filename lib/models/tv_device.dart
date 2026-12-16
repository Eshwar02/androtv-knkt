class TvDevice {
  const TvDevice({
    required this.name,
    required this.host,
    required this.port,
  });

  final String name;
  final String host;
  final int port;

  String get id => '$host:$port';
}