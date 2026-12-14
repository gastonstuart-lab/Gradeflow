import 'dart:async';
import 'dart:js_interop';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/platform/equipment_camera_result.dart';
import 'package:web/web.dart' as web;

@JS('BarcodeDetector')
external JSAny? get _barcodeDetectorGlobal;

@JS('BarcodeDetector')
extension type _Detector._(JSObject _) implements JSObject {
  external factory _Detector([JSAny options]);
  external JSPromise<JSArray<_Code>> detect(JSObject image);
}

extension type _Code._(JSObject _) implements JSObject {
  external String get rawValue;
}

class _CaptureOutcome {
  const _CaptureOutcome({this.file, this.cancelled = false});
  final web.File? file;
  final bool cancelled;
}

bool get _hasBarcodeDetector => _barcodeDetectorGlobal != null;

_Detector _createQrDetector() {
  try {
    return _Detector({'formats': ['qr_code']}.jsify()!);
  } catch (_) {
    return _Detector();
  }
}

Future<_CaptureOutcome> _captureCameraPhoto() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*';
  input.setAttribute('capture', 'environment');
  // Keep the input attached to the DOM while the external camera app is open;
  // detached file inputs can lose their change event on mobile Chrome.
  input.style
    ..position = 'fixed'
    ..left = '-9999px'
    ..top = '0'
    ..width = '1px'
    ..height = '1px'
    ..opacity = '0';
  web.document.body?.append(input);

  final completer = Completer<_CaptureOutcome>();
  Timer? focusTimer;

  late final JSFunction onChange;
  late final JSFunction onCancel;
  late final JSFunction onWindowFocus;

  void finish(_CaptureOutcome outcome) {
    focusTimer?.cancel();
    if (!completer.isCompleted) {
      completer.complete(outcome);
    }
  }

  onChange = ((web.Event _) {
    finish(_CaptureOutcome(file: input.files?.item(0)));
  }).toJS;

  onCancel = ((web.Event _) {
    finish(const _CaptureOutcome(cancelled: true));
  }).toJS;

  onWindowFocus = ((web.Event _) {
    if (completer.isCompleted) return;
    focusTimer?.cancel();
    focusTimer = Timer(const Duration(milliseconds: 2500), () {
      if (completer.isCompleted) return;
      final file = input.files?.item(0);
      finish(_CaptureOutcome(file: file, cancelled: false));
    });
  }).toJS;

  input.addEventListener('change', onChange);
  input.addEventListener('cancel', onCancel);
  web.window.addEventListener('focus', onWindowFocus);

  try {
    input.click();
    return await completer.future;
  } finally {
    focusTimer?.cancel();
    input.removeEventListener('change', onChange);
    input.removeEventListener('cancel', onCancel);
    web.window.removeEventListener('focus', onWindowFocus);
    input.remove();
  }
}

Future<List<String>> _detectRawCodes(_Detector detector, JSObject source) async {
  final codes = (await detector.detect(source).toDart).toDart;
  return [
    for (final code in codes)
      if (code.rawValue.trim().isNotEmpty) code.rawValue,
  ];
}

EquipmentLabelScanResult? _matchCodes(List<String> rawCodes) {
  for (final raw in rawCodes) {
    final parsed = parseEquipmentQrPayload(raw);
    if (parsed != null) {
      return EquipmentLabelScanResult(
        status: EquipmentScanStatus.success,
        rawValue: raw,
        deviceId: parsed,
      );
    }
  }
  return null;
}

Future<List<String>> _detectOnScaledCanvas(
  _Detector detector,
  web.ImageBitmap image, {
  required double cropFraction,
  required int maxDimension,
}) async {
  final srcWidth = image.width.toDouble();
  final srcHeight = image.height.toDouble();
  if (srcWidth <= 0 || srcHeight <= 0) return const [];

  final cropW = srcWidth * cropFraction;
  final cropH = srcHeight * cropFraction;
  final cropX = (srcWidth - cropW) / 2;
  final cropY = (srcHeight - cropH) / 2;

  final longest = cropW > cropH ? cropW : cropH;
  final scale = longest > maxDimension ? maxDimension / longest : 1.0;
  final targetW = (cropW * scale).round().clamp(1, maxDimension);
  final targetH = (cropH * scale).round().clamp(1, maxDimension);

  final canvas = web.HTMLCanvasElement()
    ..width = targetW
    ..height = targetH;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
  if (ctx == null) return const [];
  ctx.drawImage(
    image,
    cropX,
    cropY,
    cropW,
    cropH,
    0,
    0,
    targetW.toDouble(),
    targetH.toDouble(),
  );
  return _detectRawCodes(detector, canvas);
}

/// Captures a rear-camera photo in the browser and decodes a GradeFlow QR label.
Future<EquipmentLabelScanResult> scanEquipmentLabel() async {
  if (!_hasBarcodeDetector) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.unsupported,
    );
  }

  final _Detector detector;
  try {
    detector = _createQrDetector();
  } catch (_) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.unsupported,
    );
  }

  final capture = await _captureCameraPhoto();
  if (capture.cancelled) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.cancelled,
    );
  }
  final file = capture.file;
  if (file == null || file.size == 0) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.noPhotoReceived,
    );
  }

  final web.ImageBitmap image;
  try {
    image = await web.window.createImageBitmap(file).toDart;
  } catch (_) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.unreadablePhoto,
    );
  }

  try {
    final seenInvalid = <String>[];

    final fullCodes = await _detectRawCodes(detector, image);
    final fullMatch = _matchCodes(fullCodes);
    if (fullMatch != null) return fullMatch;
    seenInvalid.addAll(fullCodes);

    // High-resolution phone photos can miss small QR labels in full-frame passes;
    // retry on a normalized 1600px canvas and a center crop.
    for (final pass in const [(1.0, 1600), (0.6, 1200)]) {
      final passCodes = await _detectOnScaledCanvas(
        detector,
        image,
        cropFraction: pass.$1,
        maxDimension: pass.$2,
      );
      final match = _matchCodes(passCodes);
      if (match != null) return match;
      seenInvalid.addAll(passCodes);
    }

    if (seenInvalid.isNotEmpty) {
      return EquipmentLabelScanResult(
        status: EquipmentScanStatus.invalidLabel,
        rawValue: seenInvalid.first,
      );
    }
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.noQrFound,
    );
  } catch (_) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.unreadablePhoto,
    );
  } finally {
    image.close();
  }
}

/// Legacy wrapper returning only the raw QR payload if valid.
Future<String?> readEquipmentLabel() async {
  final result = await scanEquipmentLabel();
  return result.status == EquipmentScanStatus.success ? result.rawValue : null;
}
