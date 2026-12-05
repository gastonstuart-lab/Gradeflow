import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/personal_link_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('real bundled PNG becomes a bounded shortcut image', () async {
    final bytes = await rootBundle.load('assets/images/school_logo.png');
    final encoded = await shortcutThumbnail(bytes.buffer.asUint8List());
    final result = base64Decode(encoded);
    expect(result.length, lessThanOrEqualTo(30000));
    final codec = await ui.instantiateImageCodec(result);
    final image = (await codec.getNextFrame()).image;
    expect(image.width, lessThanOrEqualTo(96));
    expect(image.height, lessThanOrEqualTo(96));
    image.dispose();
    codec.dispose();
  });
}
