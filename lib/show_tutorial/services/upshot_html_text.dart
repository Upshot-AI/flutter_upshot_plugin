import 'package:flutter/widgets.dart';

/// Renders the tutorial description HTML (rich-text-editor output) as native
/// Flutter text, so the tooltip needs no WebView and sizes itself to its content.
///
/// Supported: p, div, h1-h6, blockquote, ul/ol/li, br, strong/b, em/i, u,
/// s/strike/del, a, span/font, and inline `style` (color, background-color,
/// font-size, font-family, font-weight, font-style, text-decoration,
/// text-align). Anything else renders as plain text.
class UpshotHtmlText extends StatelessWidget {
  final String html;
  final TextStyle baseStyle;

  const UpshotHtmlText({super.key, required this.html, required this.baseStyle});

  @override
  Widget build(BuildContext context) {
    final blocks = UpshotHtmlParser(baseStyle).parse(html);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final block in blocks)
          Padding(
            padding: EdgeInsets.only(left: block.indent),
            child: Text.rich(
              TextSpan(children: block.spans),
              textAlign: block.align,
            ),
          ),
      ],
    );
  }
}

class UpshotHtmlBlock {
  final List<InlineSpan> spans;
  final TextAlign align;
  final double indent;

  UpshotHtmlBlock(this.spans, this.align, this.indent);
}

class _OpenElement {
  final String name;
  final TextStyle style;
  final TextAlign align;

  _OpenElement(this.name, this.style, this.align);
}

class _ListState {
  final bool ordered;
  int counter = 0;

  _ListState(this.ordered);
}

class UpshotHtmlParser {
  static const _blockTags = {
    'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'li', //
    'ul', 'ol', 'section', 'article', 'header', 'footer', 'pre',
  };
  static const _voidTags = {
    'br', 'img', 'hr', 'input', 'meta', 'link', 'wbr', 'col', 'area', 'base',
    'source',
  };
  static const _skipContentTags = {'script', 'style', 'head', 'title'};
  static const _headingScale = {
    'h1': 2.0, 'h2': 1.5, 'h3': 1.17, 'h4': 1.0, 'h5': 0.83, 'h6': 0.67, //
  };
  static const _listIndent = 16.0;

  static final _tokenPattern = RegExp(
      r'<!--[\s\S]*?-->|<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>|[^<]+|<');

  final TextStyle baseStyle;
  final _open = <_OpenElement>[];
  final _lists = <_ListState>[];
  final _blocks = <UpshotHtmlBlock>[];

  List<InlineSpan>? _spans;
  TextAlign _blockAlign = TextAlign.start;
  double _blockIndent = 0;
  bool _atLineStart = true;
  String? _skipUntil;

  UpshotHtmlParser(this.baseStyle);

  TextStyle get _style => _open.isEmpty ? baseStyle : _open.last.style;
  TextAlign get _align => _open.isEmpty ? TextAlign.start : _open.last.align;

  List<UpshotHtmlBlock> parse(String html) {
    for (final match in _tokenPattern.allMatches(html)) {
      final tagName = match.group(2)?.toLowerCase();
      if (_skipUntil != null) {
        if (tagName == _skipUntil && match.group(1) == '/') {
          _skipUntil = null;
        }
        continue;
      }
      final token = match.group(0)!;
      if (token.startsWith('<!--')) {
        continue;
      }
      if (tagName == null) {
        _addText(token);
      } else if (match.group(1) == '/') {
        _closeTag(tagName);
      } else {
        _openTag(tagName, match.group(3) ?? '');
      }
    }
    _flush();
    return _blocks;
  }

  void _openTag(String name, String attributes) {
    if (_skipContentTags.contains(name)) {
      _skipUntil = name;
      return;
    }
    if (name == 'br') {
      _ensureBlock();
      _spans!.add(TextSpan(text: '\n', style: _style));
      _atLineStart = true;
      return;
    }
    if (_voidTags.contains(name)) {
      if (name == 'hr') {
        _flush();
      }
      return;
    }

    final isBlock = _blockTags.contains(name);
    if (isBlock) {
      _flush();
    }

    final css = _parseStyleAttribute(attributes);
    final style = _styleFor(name, attributes, css);
    final align = _parseAlign(css['text-align'] ??
            _attribute(attributes, 'align')?.toLowerCase()) ??
        _align;
    final selfClosing = attributes.trimRight().endsWith('/');
    if (selfClosing) {
      return;
    }
    _open.add(_OpenElement(name, style, align));

    if (name == 'ul' || name == 'ol') {
      _lists.add(_ListState(name == 'ol'));
    } else if (name == 'li') {
      _ensureBlock();
      if (_lists.isNotEmpty) {
        final list = _lists.last;
        list.counter++;
        _spans!.add(TextSpan(
            text: list.ordered ? '${list.counter}. ' : '\u2022 ',
            style: style));
      }
    }
  }

  void _closeTag(String name) {
    final index = _open.lastIndexWhere((element) => element.name == name);
    if (index == -1) {
      return;
    }
    // Close any elements the HTML left unclosed inside this one.
    for (var i = _open.length - 1; i >= index; i--) {
      final element = _open.removeAt(i);
      if (_blockTags.contains(element.name)) {
        _flush();
      }
      if ((element.name == 'ul' || element.name == 'ol') && _lists.isNotEmpty) {
        _lists.removeLast();
      }
    }
  }

  void _addText(String raw) {
    var text = _decodeEntities(raw.replaceAll(RegExp(r'\s+'), ' '));
    if (_atLineStart) {
      text = text.replaceFirst(RegExp(r'^ +'), '');
    }
    if (text.isEmpty) {
      return;
    }
    _ensureBlock();
    _spans!.add(TextSpan(text: text, style: _style));
    _atLineStart = text.endsWith(' ') || text.endsWith('\n');
  }

  void _ensureBlock() {
    if (_spans != null) {
      return;
    }
    _spans = <InlineSpan>[];
    _blockAlign = _align;
    _blockIndent = _lists.length * _listIndent;
    _atLineStart = true;
  }

  void _flush() {
    final spans = _spans;
    _spans = null;
    _atLineStart = true;
    if (spans == null || spans.isEmpty) {
      return;
    }
    // A trailing <br> adds no visible line in HTML.
    final last = spans.last;
    if (last is TextSpan && last.text == '\n' && spans.length > 1) {
      spans.removeLast();
    }
    _blocks.add(UpshotHtmlBlock(spans, _blockAlign, _blockIndent));
  }

  // ---------------------------------------------------------------- styles

  TextStyle _styleFor(String name, String attributes, Map<String, String> css) {
    var style = _style;
    final parentSize = style.fontSize ?? 16;

    switch (name) {
      case 'strong':
      case 'b':
        style = style.copyWith(fontWeight: FontWeight.bold);
        break;
      case 'em':
      case 'i':
        style = style.copyWith(fontStyle: FontStyle.italic);
        break;
      case 'u':
      case 'a':
        style = _addDecoration(style, TextDecoration.underline);
        break;
      case 's':
      case 'strike':
      case 'del':
        style = _addDecoration(style, TextDecoration.lineThrough);
        break;
      case 'font':
        final color = _parseColor(_attribute(attributes, 'color'));
        if (color != null) {
          style = style.copyWith(color: color);
        }
        style = _withFontFamily(style, _attribute(attributes, 'face'));
        break;
      default:
        final scale = _headingScale[name];
        if (scale != null) {
          style = style.copyWith(
              fontSize: (baseStyle.fontSize ?? 16) * scale,
              fontWeight: FontWeight.bold);
        }
    }

    final color = _parseColor(css['color']);
    if (color != null) {
      style = style.copyWith(color: color);
    }
    final background = _parseColor(css['background-color']);
    if (background != null) {
      style = style.copyWith(backgroundColor: background);
    }
    final fontSize = _parseFontSize(css['font-size'], parentSize);
    if (fontSize != null) {
      style = style.copyWith(fontSize: fontSize);
    }
    style = _withFontFamily(style, css['font-family']);
    final weight = css['font-weight'];
    if (weight != null) {
      if (weight == 'bold' || weight == 'bolder') {
        style = style.copyWith(fontWeight: FontWeight.bold);
      } else if (weight == 'normal' || weight == 'lighter') {
        style = style.copyWith(fontWeight: FontWeight.normal);
      } else {
        final numeric = int.tryParse(weight);
        if (numeric != null) {
          final index = ((numeric / 100).round() - 1).clamp(0, 8);
          style = style.copyWith(fontWeight: FontWeight.values[index]);
        }
      }
    }
    final fontStyle = css['font-style'];
    if (fontStyle == 'italic' || fontStyle == 'oblique') {
      style = style.copyWith(fontStyle: FontStyle.italic);
    } else if (fontStyle == 'normal') {
      style = style.copyWith(fontStyle: FontStyle.normal);
    }
    final decoration = css['text-decoration'] ?? css['text-decoration-line'];
    if (decoration != null) {
      if (decoration.contains('none')) {
        style = style.copyWith(decoration: TextDecoration.none);
      }
      if (decoration.contains('underline')) {
        style = _addDecoration(style, TextDecoration.underline);
      }
      if (decoration.contains('line-through')) {
        style = _addDecoration(style, TextDecoration.lineThrough);
      }
    }
    return style;
  }

  static TextStyle _addDecoration(TextStyle style, TextDecoration decoration) {
    final current = style.decoration;
    if (current == null || current == TextDecoration.none) {
      return style.copyWith(decoration: decoration);
    }
    return style.copyWith(
        decoration: TextDecoration.combine([current, decoration]));
  }

  static const _genericFamilies = {
    'serif', 'sans-serif', 'monospace', 'cursive', 'fantasy', 'system-ui', //
    'inherit', 'initial',
  };

  static TextStyle _withFontFamily(TextStyle style, String? value) {
    if (value == null || value.trim().isEmpty) {
      return style;
    }
    final families = value
        .split(',')
        .map((family) => family.trim().replaceAll(RegExp('["\']'), ''))
        .where((family) =>
            family.isNotEmpty &&
            !_genericFamilies.contains(family.toLowerCase()))
        .toList();
    if (families.isEmpty) {
      return style;
    }
    return style.copyWith(
        fontFamily: families.first, fontFamilyFallback: families.sublist(1));
  }

  static Map<String, String> _parseStyleAttribute(String attributes) {
    final css = <String, String>{};
    final value = _attribute(attributes, 'style');
    if (value == null) {
      return css;
    }
    for (final declaration in _decodeEntities(value).split(';')) {
      final colon = declaration.indexOf(':');
      if (colon <= 0) {
        continue;
      }
      final property = declaration.substring(0, colon).trim().toLowerCase();
      final propertyValue = declaration
          .substring(colon + 1)
          .replaceAll(RegExp(r'!important', caseSensitive: false), '')
          .trim();
      if (propertyValue.isNotEmpty) {
        css[property] = property == 'font-family'
            ? propertyValue
            : propertyValue.toLowerCase();
      }
    }
    return css;
  }

  static String? _attribute(String attributes, String name) {
    final match = RegExp(
            '(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
            caseSensitive: false)
        .firstMatch(attributes);
    if (match == null) {
      return null;
    }
    return match.group(1) ?? match.group(2) ?? match.group(3);
  }

  static TextAlign? _parseAlign(String? value) {
    switch (value) {
      case 'left':
        return TextAlign.left;
      case 'right':
        return TextAlign.right;
      case 'center':
        return TextAlign.center;
      case 'justify':
        return TextAlign.justify;
      case 'start':
        return TextAlign.start;
      case 'end':
        return TextAlign.end;
    }
    return null;
  }

  static const _sizeKeywords = {
    'xx-small': 9.0, 'x-small': 10.0, 'small': 13.0, 'medium': 16.0, //
    'large': 18.0, 'x-large': 24.0, 'xx-large': 32.0,
  };

  double? _parseFontSize(String? value, double parentSize) {
    if (value == null) {
      return null;
    }
    final keyword = _sizeKeywords[value];
    if (keyword != null) {
      return keyword;
    }
    if (value == 'smaller') {
      return parentSize / 1.2;
    }
    if (value == 'larger') {
      return parentSize * 1.2;
    }
    final match = RegExp(r'^([0-9]*\.?[0-9]+)\s*(px|pt|em|rem|%)?$')
        .firstMatch(value);
    if (match == null) {
      return null;
    }
    final number = double.parse(match.group(1)!);
    switch (match.group(2)) {
      case 'pt':
        return number * 4 / 3;
      case 'em':
        return number * parentSize;
      case 'rem':
        return number * (baseStyle.fontSize ?? 16);
      case '%':
        return parentSize * number / 100;
      default:
        return number;
    }
  }

  static const _namedColors = {
    'black': 0xFF000000, 'white': 0xFFFFFFFF, 'red': 0xFFFF0000, //
    'green': 0xFF008000, 'blue': 0xFF0000FF, 'yellow': 0xFFFFFF00,
    'orange': 0xFFFFA500, 'purple': 0xFF800080, 'gray': 0xFF808080,
    'grey': 0xFF808080, 'silver': 0xFFC0C0C0, 'maroon': 0xFF800000,
    'navy': 0xFF000080, 'teal': 0xFF008080, 'olive': 0xFF808000,
    'lime': 0xFF00FF00, 'aqua': 0xFF00FFFF, 'cyan': 0xFF00FFFF,
    'fuchsia': 0xFFFF00FF, 'magenta': 0xFFFF00FF, 'pink': 0xFFFFC0CB,
    'brown': 0xFFA52A2A, 'transparent': 0x00000000,
  };

  static Color? _parseColor(String? value) {
    if (value == null) {
      return null;
    }
    final color = value.trim().toLowerCase();
    final named = _namedColors[color];
    if (named != null) {
      return Color(named);
    }
    if (color.startsWith('#')) {
      var hex = color.substring(1);
      if (hex.length == 3 || hex.length == 4) {
        hex = hex.split('').map((c) => '$c$c').join();
      }
      if (hex.length == 6) {
        final rgb = int.tryParse(hex, radix: 16);
        return rgb == null ? null : Color(0xFF000000 | rgb);
      }
      if (hex.length == 8) {
        // CSS order is RRGGBBAA.
        final rgba = int.tryParse(hex, radix: 16);
        return rgba == null
            ? null
            : Color(((rgba & 0xFF) << 24) | (rgba >> 8));
      }
      return null;
    }
    final match =
        RegExp(r'^rgba?\(([^)]*)\)$').firstMatch(color.replaceAll(' ', ''));
    if (match != null) {
      final parts = match.group(1)!.split(',');
      if (parts.length < 3) {
        return null;
      }
      int channel(String part) {
        if (part.endsWith('%')) {
          return (double.parse(part.substring(0, part.length - 1)) * 2.55)
              .round()
              .clamp(0, 255);
        }
        return double.parse(part).round().clamp(0, 255);
      }

      try {
        final alpha = parts.length > 3 ? double.parse(parts[3]) : 1.0;
        return Color.fromARGB((alpha.clamp(0.0, 1.0) * 255).round(),
            channel(parts[0]), channel(parts[1]), channel(parts[2]));
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static const _namedEntities = {
    'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", //
    'nbsp': '\u00A0', 'ndash': '\u2013', 'mdash': '\u2014', 'hellip': '\u2026',
    'lsquo': '\u2018', 'rsquo': '\u2019', 'ldquo': '\u201C', 'rdquo': '\u201D',
    'bull': '\u2022', 'middot': '\u00B7', 'copy': '\u00A9', 'reg': '\u00AE',
    'trade': '\u2122', 'euro': '\u20AC', 'pound': '\u00A3', 'yen': '\u00A5',
    'cent': '\u00A2', 'deg': '\u00B0', 'times': '\u00D7', 'divide': '\u00F7',
    'laquo': '\u00AB', 'raquo': '\u00BB',
  };

  static String _decodeEntities(String text) {
    if (!text.contains('&')) {
      return text;
    }
    return text.replaceAllMapped(
        RegExp(r'&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);'), (match) {
      final entity = match.group(1)!;
      if (entity.startsWith('#')) {
        final isHex = entity.length > 1 && (entity[1] == 'x' || entity[1] == 'X');
        final code = int.tryParse(entity.substring(isHex ? 2 : 1),
            radix: isHex ? 16 : 10);
        if (code == null || code < 0 || code > 0x10FFFF) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      }
      return _namedEntities[entity] ?? match.group(0)!;
    });
  }
}
