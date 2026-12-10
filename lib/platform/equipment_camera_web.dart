import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

@JS('BarcodeDetector')
extension type _Detector._(JSObject _) implements JSObject {
  external factory _Detector();
  external JSPromise<JSArray<_Code>> detect(web.ImageBitmap image);
}

extension type _Code._(JSObject _) implements JSObject {
  external String get rawValue;
}

/// A supported phone can take a rear-camera photo. The image stays in the browser.
Future<String?> readEquipmentLabel() async {
  final detector = _Detector();
  final input = web.HTMLInputElement()..type = 'file'..accept = 'image/*';
  input.setAttribute('capture', 'environment');
  final result = Completer<web.File?>();
  input.addEventListener('change', ((web.Event _) {
    if (!result.isCompleted) result.complete(input.files?.item(0));
  }).toJS);
  input.addEventListener('cancel', ((web.Event _) {
    if (!result.isCompleted) result.complete(null);
  }).toJS);
  input.click();
  final file = await result.future;
  if (file == null) return null;
  final image = await web.window.createImageBitmap(file).toDart;
  try {
    final codes = (await detector.detect(image).toDart).toDart;
    return codes.length == 1 ? codes.single.rawValue : null;
  } finally {
    image.close();
  }
}
