import 'lyric_line.dart';

/// Minimum silence after a line's vocals end before showing the breathing
/// interlude dots. Short pauses under this still cause the active line to
/// rest cleanly without popping in a break row.
const kInterludeThreshold = Duration(milliseconds: 2200);

/// Minimum silence before the first line to show an intro interlude row.
const kIntroInterludeThreshold = Duration(milliseconds: 2000);

/// Minimum silent gap between consecutive words inside one line to show an
/// inline pause pulse.
const kMidLinePauseThreshold = Duration(milliseconds: 520);

class LyricsTimelineItem {
  final LyricLine? line;
  final Duration start;
  final Duration end;
  final bool showSectionHeader;
  final bool showPerformerHeader;
  final String? nextSongPart;
  final String? nextPerformer;

  const LyricsTimelineItem.line(
    LyricLine this.line,
    this.start,
    this.end, {
    this.showSectionHeader = false,
    this.showPerformerHeader = false,
  }) : nextSongPart = null,
       nextPerformer = null;

  const LyricsTimelineItem.interlude(
    this.start,
    this.end, {
    this.nextSongPart,
    this.nextPerformer,
  }) : line = null,
       showSectionHeader = false,
       showPerformerHeader = false;

  bool get isInterlude => line == null;
}

class MidLinePause {
  final int afterWordIndex;
  final int nextWordIndex;
  final Duration start;
  final Duration end;
  final double progress;

  const MidLinePause({
    required this.afterWordIndex,
    required this.nextWordIndex,
    required this.start,
    required this.end,
    required this.progress,
  });

  Duration get duration => end - start;
}

/// Builds the render timeline from parsed lines, inserting instrumental
/// interludes wherever singing genuinely pauses (intro or between lines) and
/// flagging section transitions (`Verse`, `Chorus`, `Bridge`, ...).
List<LyricsTimelineItem> buildLyricsTimeline(List<LyricLine> lines) {
  final items = <LyricsTimelineItem>[];
  if (lines.isEmpty) return items;

  if (lines.first.startTime >= kIntroInterludeThreshold) {
    items.add(
      LyricsTimelineItem.interlude(
        Duration.zero,
        lines.first.startTime,
        nextSongPart: lines.first.songPart,
        nextPerformer: lines.first.performer,
      ),
    );
  }

  var singingUntil = Duration.zero;
  String? lastSongPart;
  String? lastPerformer;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final next = i + 1 < lines.length ? lines[i + 1] : null;
    var vocalEnd = line.vocalEnd;
    for (final backing in line.backingVocals) {
      if (backing.vocalEnd > vocalEnd) vocalEnd = backing.vocalEnd;
    }
    if (vocalEnd > singingUntil) singingUntil = vocalEnd;

    final releasePad = line.hasRealWordTimings
        ? const Duration(milliseconds: 220)
        : const Duration(milliseconds: 420);
    final gapStart = singingUntil + releasePad;
    final hasInterlude =
        next != null && next.startTime - gapStart >= kInterludeThreshold;
    final lineItemEnd = hasInterlude && gapStart < line.groupEnd
        ? gapStart
        : line.groupEnd;

    final part = line.songPart?.trim();
    final showSection =
        part != null && part.isNotEmpty && part != lastSongPart;
    if (part != null && part.isNotEmpty) {
      lastSongPart = part;
    }

    final performer = line.performer?.trim();
    final showPerformer =
        performer != null && performer.isNotEmpty && performer != lastPerformer;
    if (performer != null && performer.isNotEmpty) {
      lastPerformer = performer;
    }

    items.add(
      LyricsTimelineItem.line(
        line,
        line.startTime,
        lineItemEnd,
        showSectionHeader: showSection,
        showPerformerHeader: showPerformer,
      ),
    );

    if (hasInterlude) {
      items.add(
        LyricsTimelineItem.interlude(
          gapStart,
          next.startTime,
          nextSongPart: next.songPart,
          nextPerformer: next.performer,
        ),
      );
    }
  }

  items.sort((a, b) => a.start.compareTo(b.start));
  return items;
}

/// Detects when [position] sits inside an explicit silent gap between two
/// consecutive timed words on the same line (e.g., `"I, [1.2s pause] I just"`).
MidLinePause? detectMidLinePause(LyricLine line, Duration position) {
  if (!line.hasRealWordTimings || line.words.length < 2) return null;
  final words = line.words;
  for (var i = 0; i < words.length - 1; i++) {
    final prev = words[i];
    final next = words[i + 1];
    final gap = next.startTime - prev.endTime;
    if (gap < kMidLinePauseThreshold) continue;
    if (position > prev.endTime && position < next.startTime) {
      final totalUs = gap.inMicroseconds;
      final elapsedUs = (position - prev.endTime).inMicroseconds;
      final progress = totalUs <= 0 ? 1.0 : (elapsedUs / totalUs).clamp(0.0, 1.0);
      return MidLinePause(
        afterWordIndex: i,
        nextWordIndex: i + 1,
        start: prev.endTime,
        end: next.startTime,
        progress: progress,
      );
    }
  }
  return null;
}
