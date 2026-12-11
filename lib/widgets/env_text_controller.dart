import 'package:flutter/material.dart';

/// A text controller that highlights .env lines: comments dimmed, keys in the
/// primary color, quoted values and ${VAR} references set apart, and lines that
/// are not KEY=value (which site-env would refuse) underlined in the error color.
class EnvTextController extends TextEditingController {
  EnvTextController({super.text});

  static final _entry = RegExp(r'^([A-Za-z_][A-Za-z0-9_]*)=(.*)$');
  static final _reference = RegExp(r'\$\{?[A-Za-z_][A-Za-z0-9_]*\}?');

  static bool _isBlankOrComment(String line) =>
      line.trim().isEmpty || line.trimLeft().startsWith('#');

  /// The 1-based numbers of the lines site-env would refuse.
  static List<int> invalidLines(String text) {
    final lines = text.split('\n');
    return [
      for (var i = 0; i < lines.length; i++)
        if (!_isBlankOrComment(lines[i]) &&
            !_entry.hasMatch(lines[i].replaceAll('\r', '')))
          i + 1,
    ];
  }

  /// What is wrong with [text] as a whole, or null: site-env's own checks.
  static String? problem(String text) {
    final bad = invalidLines(text);
    if (bad.isNotEmpty) {
      return '${bad.length == 1 ? 'Line' : 'Lines'} ${bad.take(5).join(', ')}'
          '${bad.length > 5 ? ', …' : ''} not KEY=value';
    }
    if (!RegExp(r'^APP_ENV=', multiLine: true).hasMatch(text)) {
      return 'APP_ENV is missing';
    }
    return null;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final colors = Theme.of(context).colorScheme;
    final lines = text.split('\n');
    return TextSpan(style: style, children: [
      for (var i = 0; i < lines.length; i++) ...[
        if (i > 0) const TextSpan(text: '\n'),
        ..._line(lines[i], colors),
      ],
    ]);
  }

  List<TextSpan> _line(String line, ColorScheme colors) {
    if (line.isEmpty) return const [];
    if (_isBlankOrComment(line)) {
      return [
        TextSpan(
          text: line,
          style: TextStyle(
              color: colors.onSurfaceVariant, fontStyle: FontStyle.italic),
        ),
      ];
    }
    final match = _entry.firstMatch(line.replaceAll('\r', ''));
    if (match == null) {
      return [
        TextSpan(
          text: line,
          style: TextStyle(
            color: colors.error,
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.wavy,
            decorationColor: colors.error,
          ),
        ),
      ];
    }
    final key = match.group(1)!;
    // The rest of the line, '\r' included, so the spans keep the text's length.
    final value = line.substring(key.length + 1);
    return [
      TextSpan(
        text: key,
        style: TextStyle(color: colors.primary, fontWeight: FontWeight.w600),
      ),
      TextSpan(text: '=', style: TextStyle(color: colors.onSurfaceVariant)),
      ..._value(value, colors),
    ];
  }

  List<TextSpan> _value(String value, ColorScheme colors) {
    final quoted = value.length >= 2 &&
        (value.startsWith('"') || value.startsWith("'")) &&
        value.trimRight().endsWith(value[0]);
    final base = TextStyle(color: quoted ? colors.tertiary : null);
    final spans = <TextSpan>[];
    var at = 0;
    // Single quotes keep ${...} literal in Symfony's Dotenv.
    if (!value.startsWith("'")) {
      for (final ref in _reference.allMatches(value)) {
        if (ref.start > at) {
          spans
              .add(TextSpan(text: value.substring(at, ref.start), style: base));
        }
        spans.add(TextSpan(
          text: ref.group(0),
          style:
              TextStyle(color: colors.secondary, fontWeight: FontWeight.w600),
        ));
        at = ref.end;
      }
    }
    if (at < value.length) {
      spans.add(TextSpan(text: value.substring(at), style: base));
    }
    return spans;
  }
}
