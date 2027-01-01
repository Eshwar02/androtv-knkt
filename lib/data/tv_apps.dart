import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class TvApp {
  const TvApp({
    required this.name,
    required this.target,
    required this.iconAsset,
    required this.icon,
    required this.color,
    this.packageName,
  });

  final String name;
  final String iconAsset;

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
    iconAsset: 'Taprol_Assets/tv-apps/youtube.png',
    target: 'https://www.youtube.com',
    icon: Icons.play_circle_fill,
    color: Color(0xFFFF0000),
    packageName: 'com.google.android.youtube.tv',
  ),
  TvApp(
    name: 'Netflix',
    iconAsset: 'Taprol_Assets/tv-apps/netflix.png',
    target: 'netflix://',
    icon: Icons.movie_filter,
    color: Color(0xFFE50914),
    packageName: 'com.netflix.ninja',
  ),
  TvApp(
    name: 'Play Games',
    iconAsset: 'assets/app_icons/play-games.png',
    target: 'com.google.android.play.games',
    icon: Icons.sports_esports,
    color: Color(0xFF34A853),
    packageName: 'com.google.android.play.games',
  ),
  TvApp(
    name: 'Prime Video',
    iconAsset: 'Taprol_Assets/tv-apps/prime-video.png',
    target: 'https://app.primevideo.com',
    icon: Icons.live_tv,
    color: Color(0xFF00A8E1),
    packageName: 'com.amazon.amazonvideo.livingroom',
  ),
  TvApp(
    name: 'Disney+',
    iconAsset: 'Taprol_Assets/tv-apps/disney-plus.png',
    target: 'https://www.disneyplus.com',
    icon: Icons.auto_awesome,
    color: Color(0xFF113CCF),
    packageName: 'com.disney.disneyplus',
  ),
  TvApp(
    name: 'Play Store',
    iconAsset: 'Taprol_Assets/tv-apps/google-play.svg',
    target: 'com.android.vending',
    icon: Icons.shop_rounded,
    color: Color(0xFF00C853),
    packageName: 'com.android.vending',
  ),
  TvApp(
    name: 'YouTube Music',
    iconAsset: 'Taprol_Assets/tv-apps/youtube-music.png',
    target: 'com.google.android.youtube.tvmusic',
    icon: Icons.music_video,
    color: Color(0xFFFF1744),
    packageName: 'com.google.android.youtube.tvmusic',
  ),
  TvApp(
    name: 'Spotify',
    iconAsset: 'Taprol_Assets/tv-apps/spotify.png',
    target: 'com.spotify.tv.android',
    icon: Icons.headphones,
    color: Color(0xFF1DB954),
    packageName: 'com.spotify.tv.android',
  ),
  TvApp(
    name: 'Plex',
    iconAsset: 'Taprol_Assets/tv-apps/plex.png',
    target: 'com.plexapp.android',
    icon: Icons.video_library,
    color: Color(0xFFE5A00D),
    packageName: 'com.plexapp.android',
  ),
  TvApp(
    name: 'Kodi',
    iconAsset: 'Taprol_Assets/tv-apps/kodi.png',
    target: 'org.xbmc.kodi',
    icon: Icons.theaters,
    color: Color(0xFF17B2E7),
    packageName: 'org.xbmc.kodi',
  ),
  TvApp(
    name: 'VLC',
    iconAsset: 'Taprol_Assets/tv-apps/vlc.png',
    target: 'org.videolan.vlc',
    icon: Icons.traffic,
    color: Color(0xFFFF8800),
    packageName: 'org.videolan.vlc',
  ),
  TvApp(
    name: 'Twitch',
    iconAsset: 'Taprol_Assets/tv-apps/twitch.png',
    target: 'tv.twitch.android.app',
    icon: Icons.live_tv_outlined,
    color: Color(0xFF9146FF),
    packageName: 'tv.twitch.android.app',
  ),
  TvApp(
    name: 'Hulu',
    iconAsset: 'Taprol_Assets/tv-apps/hulu.png',
    target: 'com.hulu.livingroomplus',
    icon: Icons.smart_display,
    color: Color(0xFF1CE783),
    packageName: 'com.hulu.livingroomplus',
  ),
  TvApp(
    name: 'Crunchyroll',
    iconAsset: 'Taprol_Assets/tv-apps/crunchyroll.png',
    target: 'com.crunchyroll.crunchyroid',
    icon: Icons.animation,
    color: Color(0xFFF47521),
    packageName: 'com.crunchyroll.crunchyroid',
  ),
  TvApp(
    name: 'Apple TV',
    iconAsset: 'Taprol_Assets/tv-apps/apple-tv.png',
    target: 'com.apple.atve.androidtv.app',
    icon: Icons.apple,
    color: Color(0xFFA2AAAD),
    packageName: 'com.apple.atve.androidtv.app',
  ),
  TvApp(
    name: 'Google TV',
    iconAsset: 'Taprol_Assets/tv-apps/google-tv.png',
    target: 'com.google.android.videos',
    icon: Icons.tv,
    color: Color(0xFF4285F4),
    packageName: 'com.google.android.videos',
  ),
  TvApp(
    name: 'Steam Link',
    iconAsset: 'assets/app_icons/steam-link.png',
    target: 'com.valvesoftware.steamlink',
    icon: Icons.sports_esports_outlined,
    color: Color(0xFF1B2838),
  ),
  TvApp(
    name: 'Xbox',
    iconAsset: 'assets/app_icons/xbox.png',
    target: 'com.microsoft.xcloud',
    icon: Icons.videogame_asset,
    color: Color(0xFF107C10),
  ),
  TvApp(
    name: 'GeForce NOW',
    iconAsset: 'assets/app_icons/geforce-now.png',
    target: 'com.nvidia.geforcenow',
    icon: Icons.cloud,
    color: Color(0xFF76B900),
  ),
  TvApp(
    name: 'Settings',
    iconAsset: 'assets/app_icons/settings.png',
    target: 'com.android.tv.settings',
    icon: Icons.settings,
    color: Color(0xFF607D8B),
    packageName: 'com.android.tv.settings',
  ),
  TvApp(
    name: 'Files',
    iconAsset: 'assets/app_icons/files.png',
    target: 'com.google.android.documentsui',
    icon: Icons.folder,
    color: Color(0xFFFFC107),
  ),
  TvApp(
    name: 'MX Player',
    target: 'com.mxtech.videoplayer.ad',
    iconAsset: 'Taprol_Assets/tv-apps/mx-player.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.mxtech.videoplayer.ad',
  ),
  TvApp(
    name: 'JioHotstar',
    target: 'in.startv.hotstar',
    iconAsset: 'Taprol_Assets/tv-apps/jiohotstar.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'in.startv.hotstar',
  ),
  TvApp(
    name: 'Sony LIV',
    target: 'com.sonyliv',
    iconAsset: 'Taprol_Assets/tv-apps/sonyliv.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.sonyliv',
  ),
  TvApp(
    name: 'ZEE5',
    target: 'com.graymatrix.did',
    iconAsset: 'Taprol_Assets/tv-apps/zee5.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.graymatrix.did',
  ),
  TvApp(
    name: 'JioTV',
    target: 'com.jio.jioplay.tv',
    iconAsset: 'Taprol_Assets/tv-apps/jio-tv.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.jio.jioplay.tv',
  ),
  TvApp(
    name: 'aha',
    target: 'ahaflix.tv',
    iconAsset: 'Taprol_Assets/tv-apps/aha.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'ahaflix.tv',
  ),
  TvApp(
    name: 'Sun NXT',
    target: 'com.suntv.sunnxt',
    iconAsset: 'Taprol_Assets/tv-apps/sun-nxt.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.suntv.sunnxt',
  ),
  TvApp(
    name: 'Jellyfin',
    target: 'org.jellyfin.androidtv',
    iconAsset: 'Taprol_Assets/tv-apps/jellyfin.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'org.jellyfin.androidtv',
  ),
  TvApp(
    name: 'Max',
    target: 'com.wbd.stream',
    iconAsset: 'Taprol_Assets/tv-apps/max.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.wbd.stream',
  ),
  TvApp(
    name: 'Paramount+',
    target: 'com.cbs.app',
    iconAsset: 'Taprol_Assets/tv-apps/paramount-plus.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.cbs.app',
  ),
  TvApp(
    name: 'Peacock',
    target: 'com.peacocktv.peacockandroid',
    iconAsset: 'Taprol_Assets/tv-apps/peacock.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.peacocktv.peacockandroid',
  ),
  TvApp(
    name: 'Tubi',
    target: 'com.tubitv',
    iconAsset: 'Taprol_Assets/tv-apps/tubi.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.tubitv',
  ),
  TvApp(
    name: 'Pluto TV',
    target: 'tv.pluto.android',
    iconAsset: 'Taprol_Assets/tv-apps/pluto-tv.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'tv.pluto.android',
  ),
  TvApp(
    name: 'Discovery+',
    target: 'com.discovery.discoveryplus.mobile',
    iconAsset: 'Taprol_Assets/tv-apps/discovery-plus.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.discovery.discoveryplus.mobile',
  ),
  TvApp(
    name: 'YouTube Kids',
    target: 'com.google.android.apps.youtube.kids',
    iconAsset: 'Taprol_Assets/tv-apps/youtube-kids.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.google.android.apps.youtube.kids',
  ),
  TvApp(
    name: 'Stremio',
    target: 'com.stremio.one',
    iconAsset: 'Taprol_Assets/tv-apps/stremio.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.stremio.one',
  ),
  TvApp(
    name: 'Amazon Music',
    target: 'com.amazon.mp3',
    iconAsset: 'Taprol_Assets/tv-apps/amazon-music.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.amazon.mp3',
  ),
  TvApp(
    name: 'TIDAL',
    target: 'com.aspiro.tidal',
    iconAsset: 'Taprol_Assets/tv-apps/tidal.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.aspiro.tidal',
  ),
  TvApp(
    name: 'FanCode',
    target: 'com.dream11sportsguru',
    iconAsset: 'Taprol_Assets/tv-apps/fancode.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.dream11sportsguru',
  ),
  TvApp(
    name: 'Airtel Xstream',
    target: 'tv.accedo.airtel.wynk',
    iconAsset: 'Taprol_Assets/tv-apps/airtel-xstream.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'tv.accedo.airtel.wynk',
  ),
  TvApp(
    name: 'Google Photos',
    target: 'com.google.android.apps.photos',
    iconAsset: 'Taprol_Assets/tv-apps/google-photos.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.google.android.apps.photos',
  ),
  TvApp(
    name: 'Puffin TV Browser',
    target: 'com.cloudmosa.puffinTV',
    iconAsset: 'Taprol_Assets/tv-apps/puffin-tv-browser.png',
    icon: Icons.smart_display_outlined,
    color: Color(0xFF528CC2),
    packageName: 'com.cloudmosa.puffinTV',
  ),
];

String? tvAppNameForPackage(String packageName) {
  for (final app in tvApps) {
    if (app.packageName == packageName) return app.name;
  }
  return null;
}

/// Bundled store artwork, displayed within the app's glass controls.
class TvAppIcon extends StatelessWidget {
  const TvAppIcon({required this.app, required this.size, super.key});

  final TvApp app;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: app.iconAsset.endsWith('.svg')
            ? SvgPicture.asset(
                app.iconAsset,
                width: size,
                height: size,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              )
            : Image.asset(
                app.iconAsset,
                width: size,
                height: size,
                fit: BoxFit.contain,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .ceil()
                    .clamp(1, 192),
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) =>
                    Icon(app.icon, color: app.color, size: size),
              ),
      );
}
