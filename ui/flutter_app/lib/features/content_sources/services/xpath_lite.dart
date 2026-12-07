import 'dart:convert';

import 'package:html/dom.dart' as dom;

/// Lightweight XPath-subset evaluator over package:html DOM nodes for WeBox/iPlayR JSON rules.
class XPathLite {
  static List<dom.Element> selectElements(dom.Node root, String xpath) {
    final trimmed = xpath.trim();
    if (trimmed.isEmpty) return const [];

    final branches = _splitTopLevelPipes(trimmed);
    final results = <dom.Element>[];
    final seen = <dom.Element>{};

    for (final branch in branches) {
      for (final el in _evaluateBranchElements(root, branch.trim())) {
        if (seen.add(el)) {
          results.add(el);
        }
      }
    }
    return results;
  }

  static String selectString(dom.Node root, String xpath) {
    final trimmed = xpath.trim();
    if (trimmed.isEmpty) return '';

    for (final branch in _splitTopLevelPipes(trimmed)) {
      final value = _evaluateBranchString(root, branch.trim());
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static List<String> _splitTopLevelPipes(String expr) {
    final parts = <String>[];
    var depth = 0;
    String? quote;
    var start = 0;
    for (var i = 0; i < expr.length; i++) {
      final ch = expr[i];
      if (quote != null) {
        if (ch == quote) quote = null;
        continue;
      }
      if (ch == "'" || ch == '"') {
        quote = ch;
      } else if (ch == '[') {
        depth++;
      } else if (ch == ']' && depth > 0) {
        depth--;
      } else if (ch == '|' && depth == 0) {
        parts.add(expr.substring(start, i));
        start = i + 1;
      }
    }
    parts.add(expr.substring(start));
    return parts;
  }

  static List<dom.Element> _evaluateBranchElements(
    dom.Node root,
    String branch,
  ) {
    final steps = _parseSteps(branch);
    if (steps.isEmpty) return const [];

    var current = <dom.Node>[root];
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      if (step.isAttribute || step.isText) {
        break;
      }
      final next = <dom.Element>[];
      final seen = <dom.Element>{};
      for (final node in current) {
        final candidates = step.descendant
            ? _descendantElements(node)
            : _childElements(node);
        for (final el in candidates) {
          if (_matchesTag(el, step.tag) &&
              _matchesPredicate(el, step.predicate)) {
            if (seen.add(el)) next.add(el);
          }
        }
      }
      if (step.index != null && step.index! > 0) {
        if (step.index! <= next.length) {
          current = [next[step.index! - 1]];
        } else {
          current = const [];
        }
      } else {
        current = next;
      }
      if (current.isEmpty) break;
    }

    return current.whereType<dom.Element>().toList(growable: false);
  }

  static String _evaluateBranchString(dom.Node root, String branch) {
    final steps = _parseSteps(branch);
    if (steps.isEmpty) return '';

    final last = steps.last;
    if (last.isAttribute || last.isText) {
      final parentBranch = steps.length == 1
          ? ''
          : _rebuildElementBranch(steps.sublist(0, steps.length - 1));
      final targets = parentBranch.isEmpty
          ? (root is dom.Element ? [root] : _childElements(root))
          : _evaluateBranchElements(root, parentBranch);
      if (targets.isEmpty) return '';
      if (last.isAttribute) {
        return (targets.first.attributes[last.attrName] ?? '').trim();
      }
      return targets.first.text.trim();
    }

    final elements = _evaluateBranchElements(root, branch);
    if (elements.isEmpty) return '';
    return elements.first.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _rebuildElementBranch(List<_XPathStep> steps) {
    final buf = StringBuffer();
    for (final s in steps) {
      buf.write(s.descendant ? '//' : '/');
      buf.write(s.tag);
      if (s.predicate != null) {
        buf.write('[${s.predicate}]');
      }
      if (s.index != null) {
        buf.write('[${s.index}]');
      }
    }
    return buf.toString();
  }

  static List<_XPathStep> _parseSteps(String branch) {
    final steps = <_XPathStep>[];
    var i = 0;
    while (i < branch.length) {
      var descendant = false;
      if (branch.startsWith('//', i)) {
        descendant = true;
        i += 2;
      } else if (branch.startsWith('/', i)) {
        i += 1;
      } else if (i == 0 && branch.startsWith('.//')) {
        descendant = true;
        i += 3;
      } else if (i == 0 && branch.startsWith('./')) {
        i += 2;
      }

      final tokenStart = i;
      var bracketDepth = 0;
      String? quote;
      while (i < branch.length) {
        final ch = branch[i];
        if (quote != null) {
          if (ch == quote) quote = null;
          i++;
          continue;
        }
        if (ch == "'" || ch == '"') {
          quote = ch;
        } else if (ch == '[') {
          bracketDepth++;
        } else if (ch == ']' && bracketDepth > 0) {
          bracketDepth--;
        } else if (ch == '/' && bracketDepth == 0) {
          break;
        }
        i++;
      }

      final rawStep = branch.substring(tokenStart, i).trim();
      if (rawStep.isEmpty) continue;
      if (rawStep == '.') continue;
      if (rawStep.startsWith('@')) {
        steps.add(_XPathStep(
          descendant: descendant,
          tag: '*',
          attrName: rawStep.substring(1).trim(),
          isAttribute: true,
        ));
        continue;
      }
      if (rawStep == 'text()') {
        steps.add(_XPathStep(
          descendant: descendant,
          tag: '*',
          isText: true,
        ));
        continue;
      }

      final bracketIdx = rawStep.indexOf('[');
      if (bracketIdx == -1) {
        steps.add(_XPathStep(descendant: descendant, tag: rawStep));
      } else {
        final tag = rawStep.substring(0, bracketIdx).trim();
        final rest = rawStep.substring(bracketIdx);
        String? pred;
        int? index;
        final predMatches = RegExp(r'\[([^\]]+)\]').allMatches(rest);
        for (final m in predMatches) {
          final inner = m.group(1)!.trim();
          final parsedIdx = int.tryParse(inner);
          if (parsedIdx != null) {
            index = parsedIdx;
          } else {
            pred = pred == null ? inner : '$pred and $inner';
          }
        }
        steps.add(_XPathStep(
          descendant: descendant,
          tag: tag.isEmpty ? '*' : tag,
          predicate: pred,
          index: index,
        ));
      }
    }
    return steps;
  }

  static Iterable<dom.Element> _childElements(dom.Node node) {
    if (node is dom.Document) {
      return node.children;
    }
    if (node is dom.Element) {
      return node.children;
    }
    return const [];
  }

  static Iterable<dom.Element> _descendantElements(dom.Node node) sync* {
    for (final child in _childElements(node)) {
      yield child;
      yield* _descendantElements(child);
    }
  }

  static bool _matchesTag(dom.Element el, String tag) {
    if (tag == '*') return true;
    return (el.localName ?? '').toLowerCase() == tag.toLowerCase();
  }

  static bool _matchesPredicate(dom.Element el, String? predicate) {
    if (predicate == null || predicate.isEmpty) return true;
    final parts = predicate.split(RegExp(r'\s+and\s+', caseSensitive: false));
    for (final part in parts) {
      if (!_matchesSinglePredicate(el, part.trim())) {
        return false;
      }
    }
    return true;
  }

  static bool _matchesSinglePredicate(dom.Element el, String pred) {
    final containsMatch = RegExp(
      r'''contains\s*\(\s*@([a-zA-Z0-9_-]+)\s*,\s*['"]([^'"]*)['"]\s*\)''',
    ).firstMatch(pred);
    if (containsMatch != null) {
      final attr = containsMatch.group(1)!;
      final needle = containsMatch.group(2)!;
      final actual = el.attributes[attr] ?? '';
      return actual.contains(needle);
    }

    final eqMatch = RegExp(
      r'''@([a-zA-Z0-9_-]+)\s*=\s*['"]([^'"]*)['"]''',
    ).firstMatch(pred);
    if (eqMatch != null) {
      final attr = eqMatch.group(1)!;
      final expected = eqMatch.group(2)!;
      return (el.attributes[attr] ?? '') == expected;
    }

    final attrOnlyMatch = RegExp(r'^@([a-zA-Z0-9_-]+)$').firstMatch(pred);
    if (attrOnlyMatch != null) {
      return el.attributes.containsKey(attrOnlyMatch.group(1)!);
    }

    return true;
  }

  static String? applyRegex(String input, String? rawOrBase64Pattern) {
    if (rawOrBase64Pattern == null || rawOrBase64Pattern.trim().isEmpty) {
      return null;
    }
    final candidates = <String>[rawOrBase64Pattern.trim()];
    final decoded = _tryDecodeBase64(rawOrBase64Pattern.trim());
    if (decoded != null && decoded.isNotEmpty) {
      candidates.insert(0, decoded);
    }

    for (final pattern in candidates) {
      try {
        final match = RegExp(pattern, dotAll: true).firstMatch(input);
        if (match != null) {
          return (match.groupCount >= 1 ? match.group(1) : match.group(0))
              ?.trim();
        }
      } catch (_) {}
    }
    return null;
  }

  static String? _tryDecodeBase64(String value) {
    if (value.length < 4 || value.length % 4 != 0) return null;
    if (!RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(value)) return null;
    try {
      final bytes = base64Decode(value);
      final text = utf8.decode(bytes);
      if (text.contains('(') ||
          text.contains('[') ||
          text.contains('http') ||
          text.contains('url')) {
        return text;
      }
    } catch (_) {}
    return null;
  }
}

class _XPathStep {
  final bool descendant;
  final String tag;
  final String? predicate;
  final int? index;
  final String? attrName;
  final bool isAttribute;
  final bool isText;

  const _XPathStep({
    required this.descendant,
    required this.tag,
    this.predicate,
    this.index,
    this.attrName,
    this.isAttribute = false,
    this.isText = false,
  });
}
