import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

class SsgDomDiff {
  factory SsgDomDiff.compare(String ssgHtml, String domHtml) {
    final ssgDoc = html.parse(ssgHtml);
    final domDoc = html.parse(domHtml);
    final ssgTexts = _extractTexts(ssgDoc.body);
    final domTexts = _extractTexts(domDoc.body);

    final diffs = <SsgTextDiff>[];
    final maxLen = ssgTexts.length > domTexts.length
        ? ssgTexts.length
        : domTexts.length;
    // Align by longest common subsequence instead of comparing by index:
    // a single insertion at the start must not shift every later node and
    // report a 100% false divergence.
    final alignment = _lcs(ssgTexts, domTexts);
    var s = 0;
    var d = 0;
    for (final match in [...alignment, (ssgTexts.length, domTexts.length)]) {
      while (s < match.$1 || d < match.$2) {
        final expected = s < match.$1 ? ssgTexts[s] : '';
        final actual = d < match.$2 ? domTexts[d] : '';
        diffs.add(
          SsgTextDiff(expected: expected, actual: actual, index: diffs.length),
        );
        if (s < match.$1) s++;
        if (d < match.$2) d++;
      }
      s = match.$1 + 1;
      d = match.$2 + 1;
    }

    final total = maxLen > 0 ? maxLen : 1;
    final percent = (diffs.length / total) * 100;
    return SsgDomDiff._(
      divergencePercent: percent,
      diffs: List.unmodifiable(diffs),
    );
  }

  SsgDomDiff._({required this.divergencePercent, required this.diffs});

  final double divergencePercent;
  final List<SsgTextDiff> diffs;

  bool get hasWarning => divergencePercent > 5.0;

  /// Longest common subsequence of text nodes as `(ssgIndex, domIndex)` pairs.
  static List<(int, int)> _lcs(List<String> a, List<String> b) {
    final lengths = List.generate(
      a.length + 1,
      (_) => List.filled(b.length + 1, 0),
    );
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        lengths[i][j] = a[i] == b[j]
            ? lengths[i + 1][j + 1] + 1
            : (lengths[i + 1][j] >= lengths[i][j + 1]
                  ? lengths[i + 1][j]
                  : lengths[i][j + 1]);
      }
    }
    final matches = <(int, int)>[];
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        matches.add((i, j));
        i++;
        j++;
      } else if (lengths[i + 1][j] >= lengths[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return matches;
  }

  static List<String> _extractTexts(Element? element) {
    final texts = <String>[];
    if (element == null) return texts;
    _walkNodes(element.nodes, texts);
    return texts;
  }

  static void _walkNodes(List<Node> nodes, List<String> out) {
    for (final node in nodes) {
      if (node is Text) {
        final t = node.text.trim();
        if (t.isNotEmpty) out.add(t);
      } else if (node is Element) {
        _walkNodes(node.nodes, out);
      }
    }
  }
}

class SsgTextDiff {
  const SsgTextDiff({
    required this.expected,
    required this.actual,
    required this.index,
  });

  final String expected;
  final String actual;
  final int index;
}
