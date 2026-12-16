import 'package:flutter/material.dart';

class TvApp {
  const TvApp({
    required this.name,
    required this.target,
    required this.icon,
    required this.color,
    this.packageName,
  });

  final String name;

  /// Deep link or Android package name used by Remote v2 app launch.
  final String target;
  final IconData icon;
  final Color color;
  final String? packageName;
}

/// Curated launcher catalog for Android TV / Google TV.
/// Remote v2 can launch apps by deep link or package, but does not expose an
/// installed-app inventory; the TV's own app drawer covers anything else.
const tvApps = <TvApp>[
  TvApp(
    name: 'YouTube',
    target: 'https://www.youtube.com',
    icon: Icons.play_circle_fill,
    color: Color(0xFFFF0000),
    packageName: 'com.google.android.youtube.tv',
  ),
  TvApp(
    name: 'Netflix',
    target: 'netflix://',
    icon: Icons.movie_filter,
    color: Color(0xFFE50914),
    packageName: 'com.netflix.ninja',
  ),
  TvApp(
    name: 'Play Games',
    target: 'com.google.android.play.games',
    icon: Icons.sports_esports,
    color: Color(0xFF34A853),
    packageName: 'com.google.android.play.games',
  ),
  TvApp(
    name: 'Prime Video',
    target: 'https://app.primevideo.com',
    icon: Icons.live_tv,
    color: Color(0xFF00A8E1),
    packageName: 'com.amazon.amazonvideo.livingroom',
  ),
  TvApp(
    name: 'Disney+',
    target: 'https://www.disneyplus.com',
    icon: Icons.auto_awesome,
    color: Color(0xFF113CCF),
    packageName: 'com.disney.disneyplus',
  ),
  TvApp(
    name: 'Play Store',
    target: 'com.android.vending',
    icon: Icons.shop_rounded,
    color: Color(0xFF00C853),
    packageName: 'com.android.vending',
  ),
  TvApp(
    name: 'YouTube Music',
    target: 'com.google.android.youtube.tvmusic',
    icon: Icons.music_video,
    color: Color(0xFFFF1744),
    packageName: 'com.google.android.youtube.tvmusic',
  ),
  TvApp(
    name: 'Spotify',
    target: 'com.spotify.tv.android',
    icon: Icons.headphones,
    color: Color(0xFF1DB954),
    packageName: 'com.spotify.tv.android',
  ),
  TvApp(
    name: 'Plex',
    target: 'com.plexapp.android',
    icon: Icons.video_library,
    color: Color(0xFFE5A00D),
    packageName: 'com.plexapp.android',
  ),
  TvApp(
    name: 'Kodi',
    target: 'org.xbmc.kodi',
    icon: Icons.theaters,
    color: Color(0xFF17B2E7),
    packageName: 'org.xbmc.kodi',
  ),
  TvApp(
    name: 'VLC',
    target: 'org.videolan.vlc',
    icon: Icons.traffic,
    color: Color(0xFFFF8800),
    packageName: 'org.videolan.vlc',
  ),
  TvApp(
    name: 'Twitch',
    target: 'tv.twitch.android.app',
    icon: Icons.live_tv_outlined,
    color: Color(0xFF9146FF),
    packageName: 'tv.twitch.android.app',
  ),
  TvApp(
    name: 'Hulu',
    target: 'com.hulu.livingroomplus',
    icon: Icons.smart_display,
    color: Color(0xFF1CE783),
    packageName: 'com.hulu.livingroomplus',
  ),
  TvApp(
    name: 'Crunchyroll',
    target: 'com.crunchyroll.crunchyroid',
    icon: Icons.animation,
    color: Color(0xFFF47521),
    packageName: 'com.crunchyroll.crunchyroid',
  ),
  TvApp(
    name: 'Apple TV',
    target: 'com.apple.atve.androidtv.app',
    icon: Icons.apple,
    color: Color(0xFFA2AAAD),
    packageName: 'com.apple.atve.androidtv.app',
  ),
  TvApp(
    name: 'Google TV',
    target: 'com.google.android.videos',
    icon: Icons.tv,
    color: Color(0xFF4285F4),
    packageName: 'com.google.android.videos',
  ),
  TvApp(
    name: 'Steam Link',
    target: 'com.valvesoftware.steamlink',
    icon: Icons.sports_esports_outlined,
    color: Color(0xFF1B2838),
  ),
  TvApp(
    name: 'Xbox',
    target: 'com.microsoft.xcloud',
    icon: Icons.videogame_asset,
    color: Color(0xFF107C10),
  ),
  TvApp(
    name: 'GeForce NOW',
    target: 'com.nvidia.geforcenow',
    icon: Icons.cloud,
    color: Color(0xFF76B900),
  ),
  TvApp(
    name: 'Settings',
    target: 'com.android.tv.settings',
    icon: Icons.settings,
    color: Color(0xFF607D8B),
    packageName: 'com.android.tv.settings',
  ),
  TvApp(
    name: 'Files',
    target: 'com.google.android.documentsui',
    icon: Icons.folder,
    color: Color(0xFFFFC107),
  ),
];

String? tvAppNameForPackage(String packageName) {
  for (final app in tvApps) {
    if (app.packageName == packageName) return app.name;
  }
  return null;
}
