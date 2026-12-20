import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../extractor/sources/youtube_innertube.dart';
import '../../theme_engine/presentation/track_artwork.dart';

final artistPortraitProvider = FutureProvider.autoDispose
    .family<String?, String>(
      (ref, name) => YouTubeInnertube.resolveArtistAvatar(name),
    );

/// Never substitute a release cover here. A single release may credit several
/// performers, and its artwork doesn't identify any one of them.
class ArtistPortrait extends StatelessWidget {
  const ArtistPortrait({
    super.key,
    required this.name,
    required this.url,
    required this.size,
    required this.background,
    required this.foreground,
  });

  final String name;
  final String? url;
  final double size;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final original = url ?? '';
    final highRes = TrackArtwork.getHighResUrl(original);
    final letter = name.trim().characters.firstOrNull?.toUpperCase() ?? '♪';
    final fallback = Center(
      child: Text(
        letter,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: size * 0.41,
          color: foreground,
        ),
      ),
    );
    Widget image(String src) => Image.network(
      src,
      cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
      fit: BoxFit.cover,
      alignment: const Alignment(0, -0.15),
      filterQuality: FilterQuality.low,
      errorBuilder: (_, __, ___) =>
          src != original ? image(original) : fallback,
      frameBuilder: (_, child, frame, __) => frame == null ? fallback : child,
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: ColoredBox(
            color: background,
            child: highRes.isEmpty ? fallback : image(highRes),
          ),
        ),
      ),
    );
  }
}
