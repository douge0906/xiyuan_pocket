import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/pdf/mini_pdf.dart';

void main() {
  test('教务课表的压缩文字流可在浏览器和客户端读取', () {
    final stream = base64Decode(
        'eJxzClHQdzNUMDRSCElTMFQwAEJDBWNTBRMDhZBcBRsLJzdXCwszCzuFkCwF1xAA37IJ/Q==');
    final bytes = Uint8List.fromList([
      ...ascii.encode(
          '%PDF-1.4\n1 0 obj\n<</Type/Page/MediaBox[0 0 595 842]/Contents 2 0 R>>\nendobj\n'
          '2 0 obj\n<</Filter/FlateDecode/Length ${stream.length}>>\nstream\n'),
      ...stream,
      ...ascii.encode('\nendstream\nendobj\n%%EOF'),
    ]);
    final page = MiniPdf.parse(bytes).extractText().single;
    expect(page.items.single.text, '课表');
  });
}
