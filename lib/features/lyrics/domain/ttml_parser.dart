import 'lrc_parser.dart';
import 'lyric_line.dart';

class TtmlDocument {
  final List<LyricLine> lines;
  final List<String> songWriters;
  final int? sourceDurationMs;
  final bool hasWordSync;
  final bool hasSyllableSync;

  const TtmlDocument({
    required this.lines,
    this.songWriters = const [],
    this.sourceDurationMs,
    this.hasWordSync = false,
    this.hasSyllableSync = false,
  });
}

/// Pure-Dart parser for Apple Music / W3C TTML (`itunes:timing="Word"`,
/// `"Syllable"`, or `"Line"`), supporting `ttm:agent` duets, `ttm:role="x-bg"`
/// background vocals, `itunes:songPart` sections, and `<songwriter>` metadata.
class TtmlParser {
  static final RegExp _tagRegex = RegExp(
    r'<(/?)([a-zA-Z0-9:_-]+)([^>]*?)(/?)>',
    dotAll: true,
  );
  static final RegExp _attrRegex = RegExp(
    r'([a-zA-Z0-9:_-]+)\s*=\s*(?:"([^"]*)"|'
    r"'([^']*)')",
    dotAll: true,
  );
  static final RegExp _songwriterRegex = RegExp(
    r'<songwriter[^>]*>(.*?)</songwriter>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _agentRegex = RegExp(
    r'<ttm:agent\b([^>]*?)(?:/>|>(.*?)</ttm:agent>)',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _agentNameRegex = RegExp(
    r'<ttm:name[^>]*>(.*?)</ttm:name>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _genericAgentName = RegExp(
    r'^(?:v\d+|vocal\s*\d*|voice\s*\d*|lead\s*\d*|backing(?:\s*vocals?)?|bg|other|group|duet|both)$',
    caseSensitive: false,
  );

  /// Filters out structural TTML agent placeholders (`v1`, `Vocal 2`, `Group`)
  /// and keeps only real artist/performer names.
  static String? cleanAgentName(String? raw) {
    if (raw == null) return null;
    final clean = unescape(raw.replaceAll(RegExp(r'<[^>]*>'), ''))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty || _genericAgentName.hasMatch(clean)) return null;
    return clean;
  }

  static Duration? parseTime(String? raw) {
    if (raw == null) return null;
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.endsWith('ms')) {
      final v = double.tryParse(s.substring(0, s.length - 2));
      return v == null ? null : Duration(microseconds: (v * 1000).round());
    }
    if (s.endsWith('s')) {
      final v = double.tryParse(s.substring(0, s.length - 1));
      return v == null ? null : Duration(microseconds: (v * 1000000).round());
    }
    final parts = s.split(':');
    if (parts.length == 1) {
      final sec = double.tryParse(parts[0]);
      return sec == null
          ? null
          : Duration(microseconds: (sec * 1000000).round());
    }
    if (parts.length == 2) {
      final min = int.tryParse(parts[0]);
      final sec = double.tryParse(parts[1]);
      if (min == null || sec == null) return null;
      return Duration(
        minutes: min,
        microseconds: (sec * 1000000).round(),
      );
    }
    if (parts.length >= 3) {
      final hrs = int.tryParse(parts[0]);
      final min = int.tryParse(parts[1]);
      final sec = double.tryParse(parts[2]);
      if (hrs == null || min == null || sec == null) return null;
      return Duration(
        hours: hrs,
        minutes: min,
        microseconds: (sec * 1000000).round(),
      );
    }
    return null;
  }

  static String unescape(String text) {
    if (!text.contains('&')) return text;
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code == null ? m.group(0)! : String.fromCharCode(code);
        })
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code == null ? m.group(0)! : String.fromCharCode(code);
        });
  }

  static Map<String, String> _attrs(String raw) {
    final map = <String, String>{};
    for (final m in _attrRegex.allMatches(raw)) {
      map[m.group(1)!] = unescape(m.group(2) ?? m.group(3) ?? '');
    }
    return map;
  }

  static TtmlDocument parse(String rawTtml) {
    if (rawTtml.trim().isEmpty || !rawTtml.contains('<tt')) {
      return const TtmlDocument(lines: []);
    }

    final writers = <String>[];
    for (final m in _songwriterRegex.allMatches(rawTtml)) {
      final name = unescape(m.group(1)!.replaceAll(RegExp(r'<[^>]*>'), '')).trim();
      if (name.isNotEmpty && !writers.contains(name)) writers.add(name);
    }

    final agentPlacements = <String, LyricPlacement>{};
    final agentPerformers = <String, String>{};
    for (final m in _agentRegex.allMatches(rawTtml)) {
      final attrs = _attrs(m.group(1)!);
      final id = attrs['xml:id'] ?? attrs['id'];
      if (id == null || id.isEmpty) continue;
      final type = (attrs['type'] ?? '').toLowerCase();
      agentPlacements[id] = _placementForAgent(
        id,
        isGroup: type == 'group',
        known: agentPlacements,
      );
      final inner = m.group(2) ?? '';
      final nameMatch = _agentNameRegex.firstMatch(inner);
      final performer = cleanAgentName(
        nameMatch?.group(1) ?? attrs['ttm:name'] ?? attrs['name'],
      );
      if (performer != null) {
        agentPerformers[id] = performer;
      }
    }

    int? sourceDurationMs;
    var timingAttr = '';
    var currentSongPart = '';
    var insideBody = false;

    final rawLines = <_RawTtmlParagraph>[];
    String? activePAttrs;
    int? activePInnerStart;
    String? activeSongPart;

    for (final match in _tagRegex.allMatches(rawTtml)) {
      final isClose = match.group(1) == '/';
      final tag = match.group(2)!.toLowerCase();
      final rawAttrs = match.group(3) ?? '';
      final isSelfClosing = match.group(4) == '/';

      if (!isClose && tag == 'tt') {
        final attrs = _attrs(rawAttrs);
        timingAttr = (attrs['itunes:timing'] ?? '').toLowerCase();
      } else if (!isClose && tag == 'body') {
        insideBody = true;
        final attrs = _attrs(rawAttrs);
        final dur = parseTime(attrs['dur']);
        if (dur != null && dur > Duration.zero) {
          sourceDurationMs = dur.inMilliseconds;
        }
      } else if (isClose && tag == 'body') {
        insideBody = false;
      } else if (insideBody && tag == 'div') {
        if (!isClose && !isSelfClosing) {
          final attrs = _attrs(rawAttrs);
          currentSongPart = (attrs['itunes:songPart'] ?? '').trim();
        } else if (isClose) {
          currentSongPart = '';
        }
      } else if (insideBody && tag == 'p') {
        if (!isClose && !isSelfClosing) {
          activePAttrs = rawAttrs;
          activePInnerStart = match.end;
          activeSongPart = currentSongPart.isEmpty ? null : currentSongPart;
        } else if (isClose && activePInnerStart != null) {
          rawLines.add(
            _RawTtmlParagraph(
              attrs: _attrs(activePAttrs ?? ''),
              innerXml: rawTtml.substring(activePInnerStart, match.start),
              songPart: activeSongPart,
            ),
          );
          activePAttrs = null;
          activePInnerStart = null;
          activeSongPart = null;
        }
      }
    }

    final parsed = <LyricLine>[];
    var hasAnyRealWordSync = false;
    var hasSyllableSplits = false;

    for (var i = 0; i < rawLines.length; i++) {
      final item = rawLines[i];
      final lineStart = parseTime(item.attrs['begin']);
      if (lineStart == null) continue;
      final explicitEnd = parseTime(item.attrs['end']);
      final durAttr = parseTime(item.attrs['dur']);
      final nextStart = i + 1 < rawLines.length
          ? parseTime(rawLines[i + 1].attrs['begin'])
          : null;
      final lineEnd = explicitEnd ??
          (durAttr != null ? lineStart + durAttr : null) ??
          nextStart;

      final agentId = item.attrs['ttm:agent'];
      final placement = agentId == null || agentId.isEmpty
          ? LyricPlacement.left
          : _placementForAgent(agentId, known: agentPlacements);
      final performer = agentId == null ? null : agentPerformers[agentId];

      final tokens = _parseParagraphTokens(item.innerXml, lineStart);
      final leadTokens = tokens.where((t) => !t.isBackground).toList();
      final bgTokens = tokens.where((t) => t.isBackground).toList();

      final hasTimedLeadSpans =
          leadTokens.isNotEmpty && leadTokens.every((t) => t.hasTiming);

      List<LyricWord> buildWords(List<_TtmlToken> list) {
        return [
          for (final t in list)
            if (t.text.trim().isNotEmpty)
              LyricWord(
                text: t.text,
                startTime: t.start!,
                endTime: t.end! > t.start!
                    ? t.end!
                    : t.start! + const Duration(milliseconds: 120),
              ),
        ];
      }

      List<LyricWord> leadWords;
      var lineHasWordSync = false;
      if (hasTimedLeadSpans && timingAttr != 'line') {
        leadWords = buildWords(leadTokens);
        lineHasWordSync = leadWords.isNotEmpty;
        if (lineHasWordSync) {
          hasAnyRealWordSync = true;
          if (leadWords.any(
            (w) => !w.endsWithWhitespace && w != leadWords.last,
          )) {
            hasSyllableSplits = true;
          }
        }
      } else {
        final plainText = _collapseSpaces(
          leadTokens.map((t) => t.text).join(),
        );
        leadWords = LrcParser.estimateWords(
          plainText,
          lineStart,
          lineEnd ?? nextStart,
        );
      }

      final leadText = leadWords.isNotEmpty
          ? leadWords.map((w) => w.text).join().trim()
          : _collapseSpaces(leadTokens.map((t) => t.text).join());

      final backingVocals = <LyricLine>[];
      if (bgTokens.isNotEmpty) {
        final bgHasTimings =
            bgTokens.every((t) => t.hasTiming) && timingAttr != 'line';
        final rawBgText = _collapseSpaces(bgTokens.map((t) => t.text).join());
        final cleanBgText = _stripOuterParens(rawBgText);
        if (cleanBgText.isNotEmpty) {
          List<LyricWord> bgWords;
          if (bgHasTimings) {
            bgWords = _stripParensFromWords(buildWords(bgTokens));
          } else {
            bgWords = LrcParser.estimateWords(
              cleanBgText,
              lineStart,
              lineEnd ?? nextStart,
            );
          }
          if (bgWords.isNotEmpty) {
            final bgStart = bgWords.first.startTime;
            final bgEnd = bgWords.fold(
              bgStart,
              (end, w) => w.endTime > end ? w.endTime : end,
            );
            backingVocals.add(
              LyricLine(
                startTime: bgStart,
                endTime: bgEnd,
                text: cleanBgText,
                words: bgWords,
                hasRealWordTimings: bgHasTimings,
                singer: agentId,
                placement: placement,
                isBacking: true,
                songPart: item.songPart,
                performer: performer,
              ),
            );
          }
        }
      }

      if (leadText.isEmpty && backingVocals.isEmpty) continue;

      if (leadText.isEmpty && backingVocals.isNotEmpty) {
        parsed.addAll(backingVocals);
        continue;
      }

      final effectiveEnd = lineEnd ??
          (leadWords.isNotEmpty
              ? leadWords.fold<Duration>(
                  lineStart,
                  (end, w) => w.endTime > end ? w.endTime : end,
                )
              : lineStart + const Duration(seconds: 4));

      parsed.add(
        LyricLine(
          startTime: lineStart,
          endTime: effectiveEnd,
          text: leadText,
          words: leadWords,
          hasRealWordTimings: lineHasWordSync,
          singer: agentId,
          placement: placement,
          backingVocals: backingVocals,
          songPart: item.songPart,
          performer: performer,
        ),
      );
    }

    parsed.sort((a, b) => a.startTime.compareTo(b.startTime));

    return TtmlDocument(
      lines: parsed,
      songWriters: writers,
      sourceDurationMs: sourceDurationMs,
      hasWordSync: hasAnyRealWordSync,
      hasSyllableSync: hasSyllableSplits || timingAttr == 'syllable',
    );
  }

  static List<_TtmlToken> _parseParagraphTokens(
    String innerXml,
    Duration fallbackStart,
  ) {
    final tokens = <_TtmlToken>[];
    final stack = <_SpanFrame>[];
    var cursor = 0;

    void appendText(String raw) {
      final decoded = unescape(raw.replaceAll(RegExp(r'\s+'), ' '));
      if (decoded.isEmpty) return;

      final activeBg = stack.any((frame) => frame.isBackground);
      _SpanFrame? timedFrame;
      for (var i = stack.length - 1; i >= 0; i--) {
        if (stack[i].begin != null) {
          timedFrame = stack[i];
          break;
        }
      }

      if (timedFrame != null) {
        final end = timedFrame.end ??
            (timedFrame.begin! + const Duration(milliseconds: 300));
        tokens.add(
          _TtmlToken(
            text: decoded,
            start: timedFrame.begin,
            end: end,
            isBackground: activeBg,
          ),
        );
        return;
      }

      // Whitespace between sibling <span> elements: preserve word separator on
      // the previous token in the same stream so syllable clustering stays accurate.
      if (decoded.trim().isEmpty) {
        for (var i = tokens.length - 1; i >= 0; i--) {
          if (tokens[i].isBackground == activeBg) {
            if (!tokens[i].text.endsWith(' ')) {
              tokens[i] = tokens[i].copyWith(text: '${tokens[i].text} ');
            }
            break;
          }
        }
        return;
      }

      tokens.add(
        _TtmlToken(
          text: decoded,
          start: null,
          end: null,
          isBackground: activeBg,
        ),
      );
    }

    for (final m in _tagRegex.allMatches(innerXml)) {
      if (m.start > cursor) {
        appendText(innerXml.substring(cursor, m.start));
      }
      cursor = m.end;

      final isClose = m.group(1) == '/';
      final tag = m.group(2)!.toLowerCase();
      final isSelfClosing = m.group(4) == '/';

      if (tag == 'br') {
        appendText(' ');
        continue;
      }
      if (tag != 'span') continue;

      if (isClose) {
        if (stack.isNotEmpty) stack.removeLast();
      } else if (!isSelfClosing) {
        final attrs = _attrs(m.group(3) ?? '');
        final role = (attrs['ttm:role'] ?? '').toLowerCase();
        final begin = parseTime(attrs['begin']);
        final end = parseTime(attrs['end']) ??
            (begin != null && parseTime(attrs['dur']) != null
                ? begin + parseTime(attrs['dur'])!
                : null);
        stack.add(
          _SpanFrame(
            begin: begin,
            end: end,
            isBackground: role == 'x-bg' ||
                (stack.isNotEmpty && stack.last.isBackground),
          ),
        );
      }
    }
    if (cursor < innerXml.length) {
      appendText(innerXml.substring(cursor));
    }

    return tokens;
  }

  static LyricPlacement _placementForAgent(
    String agent, {
    bool isGroup = false,
    required Map<String, LyricPlacement> known,
  }) {
    if (known.containsKey(agent)) return known[agent]!;
    final lower = agent.trim().toLowerCase();
    final placement = switch (lower) {
      'v1' => LyricPlacement.left,
      'v2' => LyricPlacement.right,
      'v1000' || 'both' || 'duet' => LyricPlacement.center,
      _ when isGroup => LyricPlacement.center,
      _ => known.length.isEven ? LyricPlacement.left : LyricPlacement.right,
    };
    known[agent] = placement;
    return placement;
  }

  static String _collapseSpaces(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _stripOuterParens(String s) {
    final t = s.trim();
    if (t.length >= 2 && t.startsWith('(') && t.endsWith(')')) {
      return t.substring(1, t.length - 1).trim();
    }
    return t;
  }

  static List<LyricWord> _stripParensFromWords(List<LyricWord> words) {
    if (words.isEmpty) return words;
    final joined = words.map((w) => w.text).join().trim();
    if (!(joined.startsWith('(') && joined.endsWith(')'))) return words;
    final result = <LyricWord>[];
    for (var i = 0; i < words.length; i++) {
      var text = words[i].text;
      if (i == 0) text = text.replaceFirst('(', '');
      if (i == words.length - 1) {
        text = text.replaceFirst(RegExp(r'\)\s*$'), '');
      }
      if (text.trim().isNotEmpty) {
        result.add(
          LyricWord(
            text: text,
            startTime: words[i].startTime,
            endTime: words[i].endTime,
          ),
        );
      }
    }
    return result;
  }
}

class _RawTtmlParagraph {
  final Map<String, String> attrs;
  final String innerXml;
  final String? songPart;

  const _RawTtmlParagraph({
    required this.attrs,
    required this.innerXml,
    required this.songPart,
  });
}

class _SpanFrame {
  final Duration? begin;
  final Duration? end;
  final bool isBackground;

  const _SpanFrame({
    required this.begin,
    required this.end,
    required this.isBackground,
  });
}

class _TtmlToken {
  final String text;
  final Duration? start;
  final Duration? end;
  final bool isBackground;

  const _TtmlToken({
    required this.text,
    required this.start,
    required this.end,
    required this.isBackground,
  });

  bool get hasTiming => start != null && end != null;

  _TtmlToken copyWith({String? text}) => _TtmlToken(
    text: text ?? this.text,
    start: start,
    end: end,
    isBackground: isBackground,
  );
}
