import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../extractor/models/media_track.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import '../domain/lyric_line.dart';

/// Opens a shareable visual Lyric Quote Card builder for [initialIndex] inside
/// [lines], allowing 1–4 consecutive lines to be exported as a crisp PNG card.
Future<void> showLyricQuoteCardSheet({
  required BuildContext context,
  required HookTheme theme,
  required MediaTrack? track,
  required List<LyricLine> lines,
  required int initialIndex,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: theme.colors.surface,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetCtx) => _LyricQuoteCardSheet(
      theme: theme,
      track: track,
      lines: lines,
      initialIndex: initialIndex,
    ),
  );
}

class _LyricQuoteCardSheet extends StatefulWidget {
  final HookTheme theme;
  final MediaTrack? track;
  final List<LyricLine> lines;
  final int initialIndex;

  const _LyricQuoteCardSheet({
    required this.theme,
    required this.track,
    required this.lines,
    required this.initialIndex,
  });

  @override
  State<_LyricQuoteCardSheet> createState() => _LyricQuoteCardSheetState();
}

class _LyricQuoteCardSheetState extends State<_LyricQuoteCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  late final int _startIndex;
  late int _count;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _startIndex = widget.initialIndex.clamp(0, widget.lines.length - 1);
    _count = 1;
  }

  List<LyricLine> get _selectedLines {
    final end = (_startIndex + _count).clamp(0, widget.lines.length);
    return widget.lines.sublist(_startIndex, end);
  }

  Future<void> _exportAndShare() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    HookHaptics.impact();
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final byteData = await image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (byteData != null) {
          final dir = await getTemporaryDirectory();
          final file = File(
            '${dir.path}/hook_quote_${DateTime.now().millisecondsSinceEpoch}.png',
          );
          await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
          final quoteText = _selectedLines.map((l) => l.text).join('\n');
          final caption = widget.track == null
              ? '«$quoteText»'
              : '«$quoteText»\n— ${widget.track!.artist}, ${widget.track!.title}';
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(file.path, mimeType: 'image/png')],
              text: caption,
              subject: widget.track?.title,
            ),
          );
          if (mounted) Navigator.of(context).pop();
          return;
        }
      }
      final fallbackText = _selectedLines.map((l) => l.text).join('\n');
      await SharePlus.instance.share(
        ShareParams(text: fallbackText, subject: widget.track?.title),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      final fallbackText = _selectedLines.map((l) => l.text).join('\n');
      await SharePlus.instance.share(
        ShareParams(text: fallbackText, subject: widget.track?.title),
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final selected = _selectedLines;
    final canAdd = _startIndex + _count < widget.lines.length && _count < 4;
    final canRemove = _count > 1;
    final track = widget.track;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                key: _cardKey,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    borderRadius: HookRadius.lgAll,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.alphaBlend(
                          colors.primary.withValues(alpha: 0.45),
                          const Color(0xFF14151D),
                        ),
                        Color.alphaBlend(
                          colors.secondary.withValues(alpha: 0.32),
                          const Color(0xFF0E1016),
                        ),
                      ],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                      width: 0.9,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (track != null) ...[
                            ClipRRect(
                              borderRadius: HookRadius.xsAll,
                              child: TrackArtwork(
                                url: track.artworkUrl,
                                artist: track.artist,
                                title: track.title,
                                duration: track.duration,
                                size: 48,
                                borderRadius: HookRadius.xsAll,
                                placeholderColor: colors.surface,
                                iconColor: Colors.white70,
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track?.title ?? 'Hook',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                if (track != null)
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.72,
                                      ),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      for (var i = 0; i < selected.length; i++) ...[
                        Text(
                          selected[i].text,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            height: 1.28,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (i + 1 < selected.length) const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Icon(
                            HookIcons.lyrics,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.65),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Hook',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: canRemove
                        ? () => setState(() => _count--)
                        : null,
                    icon: const Icon(HookIcons.remove, size: 16),
                    label: Text(strings.lyricsRemoveLastLine),
                  ),
                  OutlinedButton.icon(
                    onPressed: canAdd ? () => setState(() => _count++) : null,
                    icon: const Icon(HookIcons.add, size: 16),
                    label: Text(strings.lyricsIncludeMoreLines),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _exporting ? null : _exportAndShare,
                  icon: _exporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(HookIcons.share, size: 18),
                  label: Text(strings.lyricsExportCard),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
