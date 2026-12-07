/// Lightweight token-aware ES2020 -> ES2017 normalizer for Windows ChakraCore:
/// rewrites optional chaining (`?.`, `?.[...]`, `?.(...)`) and nullish coalescing (`??`)
/// while preserving string literals, template literals, comments, and regex literals.
class Es2020Downlevel {
  static String transform(String source) {
    if (!source.contains('?.') && !source.contains('??')) {
      return source;
    }

    var current = _rewriteTemplateExpressions(source);
    // Transform `?.` first, then `??`
    while (true) {
      final next = _rewriteOptionalChainingPass(current);
      if (next == current) break;
      current = next;
    }
    while (true) {
      final next = _rewriteNullishPass(current);
      if (next == current) break;
      current = next;
    }
    return current;
  }

  static String _rewriteTemplateExpressions(String source) {
    final output = StringBuffer();
    var copied = 0;
    for (final token in _tokenize(source)) {
      if (token.kind != _TokKind.literal || !token.text.startsWith('`')) {
        continue;
      }
      final template = token.text;
      final rewritten = StringBuffer();
      var templateCopied = 0;
      var index = 1;
      while (index < template.length - 1) {
        if (template[index] == r'\') {
          index += 2;
          continue;
        }
        if (template.startsWith(r'${', index)) {
          final expressionStart = index + 2;
          final expressionTokens = _tokenize(
            template.substring(expressionStart),
            stopAtClosingBrace: true,
          );
          if (expressionTokens.isEmpty || expressionTokens.last.text != '}') {
            break;
          }
          final expressionEnd = expressionStart + expressionTokens.last.start;
          rewritten.write(template.substring(templateCopied, expressionStart));
          rewritten.write(
              transform(template.substring(expressionStart, expressionEnd)));
          templateCopied = expressionEnd;
          index = expressionEnd + 1;
          continue;
        }
        index++;
      }
      rewritten.write(template.substring(templateCopied));
      output.write(source.substring(copied, token.start));
      output.write(rewritten);
      copied = token.end;
    }
    output.write(source.substring(copied));
    return output.toString();
  }

  static String _rewriteOptionalChainingPass(String src) {
    final tokens = _tokenize(src);
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i].kind != _TokKind.punct || tokens[i].text != '?.') {
        continue;
      }
      final lhsEnd = i;
      final lhsStart = _findExprStart(tokens, lhsEnd - 1);
      if (lhsStart < 0) continue;

      final lhs = _joinTokens(tokens, lhsStart, lhsEnd);
      // Skip `?.` when preceded by keywords that aren't expressions
      if (lhs.trim().isEmpty) continue;

      // Determine member/call/index chain starting after `?.`
      if (i + 1 >= tokens.length) continue;
      final after = tokens[i + 1];
      String rhsAccess;
      int rhsEnd;
      if (after.text == '[') {
        final close = _findMatchingClose(tokens, i + 1, '[', ']');
        if (close < 0) continue;
        rhsAccess = _joinTokens(tokens, i + 1, close + 1);
        rhsEnd = close + 1;
      } else if (after.text == '(') {
        final close = _findMatchingClose(tokens, i + 1, '(', ')');
        if (close < 0) continue;
        rhsAccess = _joinTokens(tokens, i + 1, close + 1);
        rhsEnd = close + 1;
      } else {
        rhsAccess = '.${after.text}';
        rhsEnd = i + 2;
      }

      while (rhsEnd < tokens.length) {
        final next = tokens[rhsEnd];
        if (next.text == '.' && rhsEnd + 1 < tokens.length) {
          rhsEnd += 2;
        } else if (next.text == '[' || next.text == '(') {
          final close = _findMatchingClose(
            tokens,
            rhsEnd,
            next.text,
            next.text == '[' ? ']' : ')',
          );
          if (close < 0) break;
          rhsEnd = close + 1;
        } else {
          break;
        }
      }
      if (after.text == '[' || after.text == '(') {
        rhsAccess = _joinTokens(tokens, i + 1, rhsEnd);
      } else {
        rhsAccess = '.${_joinTokens(tokens, i + 1, rhsEnd)}';
      }

      // Wrap in IIFE-free safe expression using temp global-safe helper?
      // Using `(function(__o){ return (__o === null || __o === undefined) ? undefined : __o<rhs>; })(<lhs>)`
      // avoids evaluating `<lhs>` twice even when `<lhs>` is a function call!
      final replacement =
          '(function(__o){return(__o===null||__o===undefined)?undefined:__o$rhsAccess;})($lhs)';
      final prefix = src.substring(0, tokens[lhsStart].start);
      final suffix = src.substring(tokens[rhsEnd - 1].end);
      return '$prefix$replacement$suffix';
    }
    return src;
  }

  static String _rewriteNullishPass(String src) {
    final tokens = _tokenize(src);
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i].kind != _TokKind.punct || tokens[i].text != '??') {
        continue;
      }
      final lhsStart = _findExprStart(tokens, i - 1);
      final rhsEnd = _findExprEnd(tokens, i + 1);
      if (lhsStart < 0 || rhsEnd <= i + 1) continue;

      final lhs = _joinTokens(tokens, lhsStart, i);
      final rhs = _joinTokens(tokens, i + 1, rhsEnd);
      final replacement =
          '(function(__v){return(__v!==null&&__v!==undefined)?__v:($rhs);})($lhs)';
      final prefix = src.substring(0, tokens[lhsStart].start);
      final suffix = src.substring(tokens[rhsEnd - 1].end);
      return '$prefix$replacement$suffix';
    }
    return src;
  }

  static int _findExprStart(List<_Tok> tokens, int idx) {
    if (idx < 0) return -1;
    var i = idx;
    while (i >= 0) {
      final t = tokens[i];
      if (t.text == ')' || t.text == ']' || t.text == '}') {
        final open = t.text == ')' ? '(' : (t.text == ']' ? '[' : '{');
        final match = _findMatchingOpen(tokens, i, open, t.text);
        if (match < 0) break;
        i = match - 1;
        // Continue backwards if preceded by `.` or `?.` or identifier (call/member)
        if (i >= 0 &&
            (tokens[i].kind == _TokKind.ident ||
                tokens[i].text == '.' ||
                tokens[i].text == '?.' ||
                tokens[i].text == ')' ||
                tokens[i].text == ']')) {
          continue;
        }
        return match;
      }
      if (t.kind == _TokKind.ident ||
          t.kind == _TokKind.literal ||
          t.text == '.' ||
          t.text == '?.') {
        if (i > 0 &&
            (tokens[i - 1].text == '.' ||
                tokens[i - 1].text == '?.' ||
                (t.text == '.' || t.text == '?.'))) {
          i--;
          continue;
        }
        return i;
      }
      break;
    }
    return i + 1 < tokens.length ? i + 1 : -1;
  }

  static int _findExprEnd(List<_Tok> tokens, int idx) {
    if (idx >= tokens.length) return -1;
    var i = idx;
    // Allow prefix unary operators (!, typeof, void, -, +)
    while (i < tokens.length &&
        (tokens[i].text == '!' ||
            tokens[i].text == '-' ||
            tokens[i].text == '+' ||
            tokens[i].text == 'typeof' ||
            tokens[i].text == 'void')) {
      i++;
    }
    while (i < tokens.length) {
      final t = tokens[i];
      if (t.text == '(' || t.text == '[' || t.text == '{') {
        final close = t.text == '(' ? ')' : (t.text == '[' ? ']' : '}');
        final match = _findMatchingClose(tokens, i, t.text, close);
        if (match < 0) return i;
        i = match + 1;
        if (i < tokens.length &&
            (tokens[i].text == '.' ||
                tokens[i].text == '?.' ||
                tokens[i].text == '(' ||
                tokens[i].text == '[')) {
          continue;
        }
        return i;
      }
      if (t.kind == _TokKind.ident || t.kind == _TokKind.literal) {
        i++;
        if (i < tokens.length &&
            (tokens[i].text == '.' ||
                tokens[i].text == '?.' ||
                tokens[i].text == '(' ||
                tokens[i].text == '[')) {
          continue;
        }
        return i;
      }
      if (t.text == '.' || t.text == '?.') {
        i++;
        continue;
      }
      break;
    }
    return i;
  }

  static int _findMatchingClose(
      List<_Tok> tokens, int openIdx, String open, String close) {
    var depth = 0;
    for (var i = openIdx; i < tokens.length; i++) {
      if (tokens[i].text == open) depth++;
      if (tokens[i].text == close) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  static int _findMatchingOpen(
      List<_Tok> tokens, int closeIdx, String open, String close) {
    var depth = 0;
    for (var i = closeIdx; i >= 0; i--) {
      if (tokens[i].text == close) depth++;
      if (tokens[i].text == open) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  static String _joinTokens(List<_Tok> tokens, int start, int end) {
    if (start >= end) return '';
    return tokens.first.source
        .substring(tokens[start].start, tokens[end - 1].end);
  }

  static List<_Tok> _tokenize(String src, {bool stopAtClosingBrace = false}) {
    final out = <_Tok>[];
    var i = 0;
    final len = src.length;
    var braceDepth = 0;

    bool prevAllowsRegex() {
      if (out.isEmpty) return true;
      final last = out.last;
      if (last.kind == _TokKind.punct) {
        return last.text != ')' &&
            last.text != ']' &&
            last.text != '++' &&
            last.text != '--';
      }
      if (last.kind == _TokKind.ident) {
        return const {
          'return',
          'case',
          'throw',
          'else',
          'typeof',
          'void',
          'delete',
          'in',
          'of',
          'instanceof',
          'await',
          'yield',
        }.contains(last.text);
      }
      return false;
    }

    while (i < len) {
      final ch = src[i];
      if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
        i++;
        continue;
      }
      // Line comment
      if (ch == '/' && i + 1 < len && src[i + 1] == '/') {
        i += 2;
        while (i < len && src[i] != '\n') i++;
        continue;
      }
      // Block comment
      if (ch == '/' && i + 1 < len && src[i + 1] == '*') {
        final end = src.indexOf('*/', i + 2);
        i = end < 0 ? len : end + 2;
        continue;
      }
      // Strings
      if (ch == '"' || ch == "'" || ch == '`') {
        final start = i;
        final quote = ch;
        i++;
        while (i < len) {
          if (src[i] == r'\') {
            i += 2;
            continue;
          }
          if (quote == '`' &&
              src[i] == r'$' &&
              i + 1 < len &&
              src[i + 1] == '{') {
            final expressionStart = i + 2;
            final expressionTokens = _tokenize(
              src.substring(expressionStart),
              stopAtClosingBrace: true,
            );
            i = expressionTokens.isNotEmpty && expressionTokens.last.text == '}'
                ? expressionStart + expressionTokens.last.end
                : len;
            continue;
          }
          if (src[i] == quote) {
            i++;
            break;
          }
          i++;
        }
        out.add(_Tok(src, _TokKind.literal, src.substring(start, i), start, i));
        continue;
      }
      // Regex literal
      if (ch == '/' && prevAllowsRegex()) {
        final start = i;
        i++;
        var inClass = false;
        while (i < len) {
          if (src[i] == r'\') {
            i += 2;
            continue;
          }
          if (src[i] == '[')
            inClass = true;
          else if (src[i] == ']')
            inClass = false;
          else if (src[i] == '/' && !inClass) {
            i++;
            while (i < len && RegExp(r'[a-zA-Z]').hasMatch(src[i])) i++;
            break;
          } else if (src[i] == '\n') {
            break;
          }
          i++;
        }
        out.add(_Tok(src, _TokKind.literal, src.substring(start, i), start, i));
        continue;
      }
      // Multi-char punctuators
      if (src.startsWith('?.', i)) {
        // Distinguish `?.` from ternary `x ? .5 : 1`
        final nextCh = i + 2 < len ? src[i + 2] : '';
        if (!RegExp(r'[0-9]').hasMatch(nextCh)) {
          out.add(_Tok(src, _TokKind.punct, '?.', i, i + 2));
          i += 2;
          continue;
        }
      }
      if (src.startsWith('??', i)) {
        out.add(_Tok(src, _TokKind.punct, '??', i, i + 2));
        i += 2;
        continue;
      }
      var matchedOp = false;
      for (final op in const [
        '===',
        '!==',
        '++',
        '--',
        '==',
        '!=',
        '<=',
        '>=',
        '&&',
        '||',
        '=>'
      ]) {
        if (src.startsWith(op, i)) {
          out.add(_Tok(src, _TokKind.punct, op, i, i + op.length));
          i += op.length;
          matchedOp = true;
          break;
        }
      }
      if (matchedOp) continue;
      if (!_isIdentStart(ch) && !_isDigit(ch)) {
        out.add(_Tok(src, _TokKind.punct, ch, i, i + 1));
        i++;
        if (ch == '{') braceDepth++;
        if (ch == '}') {
          if (stopAtClosingBrace && braceDepth == 0) return out;
          braceDepth--;
        }
        continue;
      }
      // Numbers
      if (_isDigit(ch)) {
        final start = i;
        while (i < len &&
            (_isDigit(src[i]) ||
                src[i] == '.' ||
                src[i] == 'x' ||
                (src[i].codeUnitAt(0) >= 97 && src[i].codeUnitAt(0) <= 102) ||
                (src[i].codeUnitAt(0) >= 65 && src[i].codeUnitAt(0) <= 70))) {
          i++;
        }
        out.add(_Tok(src, _TokKind.literal, src.substring(start, i), start, i));
        continue;
      }
      // Identifiers / keywords
      if (_isIdentStart(ch)) {
        final start = i;
        while (i < len && (_isIdentStart(src[i]) || _isDigit(src[i]))) {
          i++;
        }
        final word = src.substring(start, i);
        out.add(_Tok(src, _TokKind.ident, word, start, i));
        continue;
      }
      out.add(_Tok(src, _TokKind.punct, ch, i, i + 1));
      i++;
    }
    return out;
  }

  static bool _isDigit(String c) {
    final code = c.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }

  static bool _isIdentStart(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122) ||
        c == '_' ||
        c == r'$';
  }
}

enum _TokKind { ident, literal, punct }

class _Tok {
  const _Tok(this.source, this.kind, this.text, this.start, this.end);

  final String source;
  final _TokKind kind;
  final String text;
  final int start;
  final int end;
}
