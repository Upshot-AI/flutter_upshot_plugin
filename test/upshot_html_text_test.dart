import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_upshot_plugin/show_tutorial/services/upshot_html_text.dart';

const _base = TextStyle(fontSize: 16, color: Colors.black);

List<UpshotHtmlBlock> _parse(String html) =>
    UpshotHtmlParser(_base).parse(html);

String _plain(UpshotHtmlBlock block) => block.spans
    .map((span) => span.toPlainText(includeSemanticsLabels: false))
    .join();

TextSpan _spanWithText(UpshotHtmlBlock block, String text) => block.spans
    .whereType<TextSpan>()
    .firstWhere((span) => span.text?.contains(text) ?? false);

void main() {
  test('dashboard editor output keeps styles, entities and line breaks', () {
    final blocks = _parse(
        '<p style="font-family: Arial, proxima-nova, sans-serif; color: #000000; text-align: left;">'
        '<span style="text-decoration: underline; color: #f8cac6;"><em><strong>'
        'Comment-1:For Testing - !@#\$%^&amp;*</strong></em></span><br />'
        '<span style="color: #f8cac6;">Demo;&nbsp;&lt;tag&gt;</span></p>');

    expect(blocks, hasLength(1));
    expect(blocks.single.align, TextAlign.left);
    expect(_plain(blocks.single),
        'Comment-1:For Testing - !@#\$%^&*\nDemo; <tag>');

    final styled = _spanWithText(blocks.single, 'Comment-1').style!;
    expect(styled.color, const Color(0xFFF8CAC6));
    expect(styled.fontWeight, FontWeight.bold);
    expect(styled.fontStyle, FontStyle.italic);
    expect(styled.decoration, TextDecoration.underline);
    expect(styled.fontFamily, 'Arial');
    expect(styled.fontFamilyFallback, ['proxima-nova']);
    expect(styled.fontSize, 16);
  });

  test('paragraphs become blocks and whitespace collapses', () {
    final blocks = _parse('<p>  Hello\n   world </p>\n<p style="text-align:center">Two</p>');
    expect(blocks.map(_plain), ['Hello world ', 'Two']);
    expect(blocks[1].align, TextAlign.center);
  });

  test('lists get markers and indentation', () {
    final blocks = _parse('<ul><li>One</li><li>Two</li></ul><ol><li>A</li><li>B</li></ol>');
    expect(blocks.map(_plain), ['• One', '• Two', '1. A', '2. B']);
    expect(blocks.every((block) => block.indent == 16), isTrue);
  });

  test('font sizes resolve against the parent', () {
    final blocks = _parse(
        '<p><span style="font-size: 24px">px</span><span style="font-size: 1.5em">em</span>'
        '<span style="font-size: 12pt">pt</span></p><h1>Head</h1>');
    expect(_spanWithText(blocks[0], 'px').style!.fontSize, 24);
    expect(_spanWithText(blocks[0], 'em').style!.fontSize, 24);
    expect(_spanWithText(blocks[0], 'pt').style!.fontSize, 16);
    expect(_spanWithText(blocks[1], 'Head').style!.fontSize, 32);
  });

  test('unclosed tags and script content do not break parsing', () {
    final blocks = _parse('<p><strong>bold <em>both</p><script>alert(1)</script>after');
    expect(blocks.map(_plain), ['bold both', 'after']);
    expect(_spanWithText(blocks[1], 'after').style!.fontWeight, isNull);
  });

  test('rgb colors and plain text without tags', () {
    final blocks = _parse('<span style="color: rgb(255, 0, 0)">red</span> plain');
    expect(_spanWithText(blocks.single, 'red').style!.color,
        const Color(0xFFFF0000));
    expect(_plain(blocks.single), 'red plain');
  });

  testWidgets('renders inside a constrained tooltip', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          child: UpshotHtmlText(
              html: '<p>Hello <strong>there</strong></p><p>&nbsp;</p>',
              baseStyle: _base),
        ),
      ),
    ));
    expect(find.byType(RichText), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
