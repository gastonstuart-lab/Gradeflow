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

@JS('jsQR')
external JSAny? get _jsQrGlobal;

@JS('jsQR')
external _JsQrCode? _jsQrDecode(
  JSUint8ClampedArray data,
  int width,
  int height, [
  JSAny? options,
]);

extension type _JsQrCode._(JSObject _) implements JSObject {
  external String? get data;
}

class _CaptureOutcome {
  const _CaptureOutcome({this.file, this.cancelled = false});
  final web.File? file;
  final bool cancelled;
}

enum _LiveChoice { photoFallback, cancelled }

bool get _hasBarcodeDetector => _barcodeDetectorGlobal != null;
bool get _hasJsQr => _jsQrGlobal != null;

_Detector? _tryCreateQrDetector() {
  if (!_hasBarcodeDetector) return null;
  try {
    return _Detector({'formats': ['qr_code']}.jsify()!);
  } catch (_) {
    try {
      return _Detector();
    } catch (_) {
      return null;
    }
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
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final parsed = parseEquipmentQrPayload(trimmed);
    if (parsed != null) {
      return EquipmentLabelScanResult(
        status: EquipmentScanStatus.success,
        rawValue: trimmed,
        deviceId: parsed,
      );
    }
    if (trimmed.startsWith('GF-EQ:')) {
      final candidate = trimmed.substring(6).trim();
      if (RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(candidate)) {
        return EquipmentLabelScanResult(
          status: EquipmentScanStatus.success,
          rawValue: trimmed,
          deviceId: candidate,
        );
      }
    }
  }
  return null;
}

web.HTMLCanvasElement? _renderVideoCrop(
  web.HTMLVideoElement video, {
  required double cropFraction,
  required int maxDimension,
}) {
  final srcWidth = video.videoWidth.toDouble();
  final srcHeight = video.videoHeight.toDouble();
  if (srcWidth <= 0 || srcHeight <= 0) return null;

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
  if (ctx == null) return null;
  ctx.drawImage(
    video,
    cropX,
    cropY,
    cropW,
    cropH,
    0,
    0,
    targetW.toDouble(),
    targetH.toDouble(),
  );
  return canvas;
}

web.HTMLCanvasElement? _renderBitmapCrop(
  web.ImageBitmap image, {
  required double cropFraction,
  required int maxDimension,
}) {
  final srcWidth = image.width.toDouble();
  final srcHeight = image.height.toDouble();
  if (srcWidth <= 0 || srcHeight <= 0) return null;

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
  if (ctx == null) return null;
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
  return canvas;
}

String? _decodeCanvasWithJsQr(web.HTMLCanvasElement canvas) {
  if (!_hasJsQr) return null;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
  if (ctx == null) return null;
  final imageData = ctx.getImageData(0, 0, canvas.width, canvas.height);
  final result = _jsQrDecode(
    imageData.data,
    canvas.width,
    canvas.height,
    {'inversionAttempts': 'attemptBoth'}.jsify(),
  );
  final value = result?.data?.trim();
  return value == null || value.isEmpty ? null : value;
}

Future<EquipmentLabelScanResult?> _tryLiveStreamScan(_Detector? detector) async {
  final body = web.document.body;
  if (body == null) return null;

  final web.MediaStream stream;
  try {
    final constraints = web.MediaStreamConstraints(
      video: {
        'facingMode': {'ideal': 'environment'},
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      }.jsify()!,
    );
    stream =
        await web.window.navigator.mediaDevices.getUserMedia(constraints).toDart;
  } catch (_) {
    return null;
  }

  final overlay = web.HTMLDivElement()
    ..style.position = 'fixed'
    ..style.inset = '0'
    ..style.zIndex = '2147483647'
    ..style.background = 'rgba(10, 14, 20, 0.94)'
    ..style.display = 'flex'
    ..style.flexDirection = 'column'
    ..style.alignItems = 'center'
    ..style.justifyContent = 'center'
    ..style.padding = '16px'
    ..style.gap = '14px';

  final prompt = web.HTMLDivElement()
    ..textContent = 'Point camera at GradeFlow QR label'
    ..style.color = '#ffffff'
    ..style.fontFamily = 'sans-serif'
    ..style.fontSize = '16px'
    ..style.fontWeight = '600'
    ..style.textAlign = 'center';

  final frameBox = web.HTMLDivElement()
    ..style.position = 'relative'
    ..style.width = 'min(92vw, 420px)'
    ..style.aspectRatio = '4 / 3'
    ..style.borderRadius = '16px'
    ..style.overflow = 'hidden'
    ..style.border = '2px solid rgba(56, 189, 248, 0.85)'
    ..style.background = '#000000';

  final video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..style.width = '100%'
    ..style.height = '100%'
    ..style.objectFit = 'cover';
  video.setAttribute('playsinline', 'true');
  video.srcObject = stream;

  final guide = web.HTMLDivElement()
    ..style.position = 'absolute'
    ..style.left = '20%'
    ..style.top = '18%'
    ..style.width = '60%'
    ..style.height = '64%'
    ..style.border = '2px dashed rgba(255, 255, 255, 0.85)'
    ..style.borderRadius = '12px'
    ..style.pointerEvents = 'none';

  frameBox.append(video);
  frameBox.append(guide);

  final actions = web.HTMLDivElement()
    ..style.display = 'flex'
    ..style.gap = '12px'
    ..style.flexWrap = 'wrap'
    ..style.justifyContent = 'center';

  final photoBtn = web.HTMLButtonElement()
    ..textContent = 'Take photo instead'
    ..style.padding = '10px 16px'
    ..style.borderRadius = '10px'
    ..style.border = '1px solid rgba(255,255,255,0.35)'
    ..style.background = 'rgba(255,255,255,0.12)'
    ..style.color = '#ffffff'
    ..style.fontSize = '14px'
    ..style.cursor = 'pointer';

  final cancelBtn = web.HTMLButtonElement()
    ..textContent = 'Cancel'
    ..style.padding = '10px 18px'
    ..style.borderRadius = '10px'
    ..style.border = 'none'
    ..style.background = '#ef4444'
    ..style.color = '#ffffff'
    ..style.fontSize = '14px'
    ..style.fontWeight = '600'
    ..style.cursor = 'pointer';

  actions.append(photoBtn);
  actions.append(cancelBtn);
  overlay.append(prompt);
  overlay.append(frameBox);
  overlay.append(actions);
  body.append(overlay);

  final completer = Completer<(EquipmentLabelScanResult?, _LiveChoice?)>();
  Timer? scanTimer;
  var decodingFrame = false;

  void finish(EquipmentLabelScanResult? result, _LiveChoice? choice) {
    scanTimer?.cancel();
    if (!completer.isCompleted) {
      completer.complete((result, choice));
    }
  }

  final onPhoto = ((web.Event _) {
    finish(null, _LiveChoice.photoFallback);
  }).toJS;
  final onCancel = ((web.Event _) {
    finish(null, _LiveChoice.cancelled);
  }).toJS;

  photoBtn.addEventListener('click', onPhoto);
  cancelBtn.addEventListener('click', onCancel);

  try {
    await video.play().toDart;
    scanTimer = Timer.periodic(const Duration(milliseconds: 160), (_) async {
      if (completer.isCompleted || decodingFrame) return;
      if (video.videoWidth <= 0 || video.videoHeight <= 0) return;
      decodingFrame = true;
      try {
        for (final pass in const [(0.65, 720), (1.0, 960)]) {
          if (completer.isCompleted) break;
          final canvas = _renderVideoCrop(
            video,
            cropFraction: pass.$1,
            maxDimension: pass.$2,
          );
          if (canvas == null) continue;
          if (detector != null) {
            try {
              final codes = await _detectRawCodes(detector, canvas);
              final match = _matchCodes(codes);
              if (match != null) {
                finish(match, null);
                return;
              }
            } catch (_) {}
          }
          if (_hasJsQr) {
            final decoded = _decodeCanvasWithJsQr(canvas);
            if (decoded != null) {
              final match = _matchCodes([decoded]);
              if (match != null) {
                finish(match, null);
                return;
              }
            }
          }
        }
      } finally {
        decodingFrame = false;
      }
    });

    final (result, choice) = await completer.future;
    if (result != null) return result;
    if (choice == _LiveChoice.cancelled) {
      return const EquipmentLabelScanResult(
        status: EquipmentScanStatus.cancelled,
      );
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    scanTimer?.cancel();
    photoBtn.removeEventListener('click', onPhoto);
    cancelBtn.removeEventListener('click', onCancel);
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
    overlay.remove();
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

Future<EquipmentLabelScanResult> _scanViaPhotoCapture(
  _Detector? detector,
) async {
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

    if (detector != null) {
      try {
        final fullCodes = await _detectRawCodes(detector, image);
        final fullMatch = _matchCodes(fullCodes);
        if (fullMatch != null) return fullMatch;
        seenInvalid.addAll(fullCodes);
      } catch (_) {}
    }

    for (final pass in const [(1.0, 1200), (0.65, 1000), (0.4, 800)]) {
      final canvas = _renderBitmapCrop(
        image,
        cropFraction: pass.$1,
        maxDimension: pass.$2,
      );
      if (canvas == null) continue;

      if (detector != null) {
        try {
          final passCodes = await _detectRawCodes(detector, canvas);
          final match = _matchCodes(passCodes);
          if (match != null) return match;
          seenInvalid.addAll(passCodes);
        } catch (_) {}
      }

      if (_hasJsQr) {
        final decoded = _decodeCanvasWithJsQr(canvas);
        if (decoded != null) {
          final match = _matchCodes([decoded]);
          if (match != null) return match;
          seenInvalid.add(decoded);
        }
      }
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

/// Opens a live in-browser QR scanner when available, falling back to
/// rear-camera photo capture if live video is unavailable or declined.
Future<EquipmentLabelScanResult> scanEquipmentLabel() async {
  final detector = _tryCreateQrDetector();
  if (detector == null && !_hasJsQr) {
    return const EquipmentLabelScanResult(
      status: EquipmentScanStatus.unsupported,
    );
  }

  final liveResult = await _tryLiveStreamScan(detector);
  if (liveResult != null) return liveResult;

  return _scanViaPhotoCapture(detector);
}

/// Legacy wrapper returning only the raw QR payload if valid.
Future<String?> readEquipmentLabel() async {
  final result = await scanEquipmentLabel();
  return result.status == EquipmentScanStatus.success ? result.rawValue : null;
}

/// Opens a single live camera session to scan multiple GradeFlow QR labels
/// in succession, deduplicating repeats and reporting live progress.
Future<List<String>> scanEquipmentLabelsBatch({
  required int targetCount,
  List<String> initialScanned = const [],
}) async {
  final scanned = <String>[...initialScanned];
  final seen = <String>{...initialScanned};
  final detector = _tryCreateQrDetector();
  if (detector == null && !_hasJsQr) return scanned;

  final body = web.document.body;
  if (body == null) return scanned;

  final web.MediaStream stream;
  try {
    final constraints = web.MediaStreamConstraints(
      video: {
        'facingMode': {'ideal': 'environment'},
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      }.jsify()!,
    );
    stream =
        await web.window.navigator.mediaDevices.getUserMedia(constraints).toDart;
  } catch (_) {
    final single = await _scanViaPhotoCapture(detector);
    if (single.status == EquipmentScanStatus.success &&
        single.deviceId != null &&
        seen.add(single.deviceId!)) {
      scanned.add(single.deviceId!);
    }
    return scanned;
  }

  final overlay = web.HTMLDivElement()
    ..style.position = 'fixed'
    ..style.inset = '0'
    ..style.zIndex = '2147483647'
    ..style.background = 'rgba(10, 14, 20, 0.94)'
    ..style.display = 'flex'
    ..style.flexDirection = 'column'
    ..style.alignItems = 'center'
    ..style.justifyContent = 'center'
    ..style.padding = '16px'
    ..style.gap = '12px';

  final prompt = web.HTMLDivElement()
    ..textContent = '${scanned.length} of $targetCount scanned'
    ..style.color = '#ffffff'
    ..style.fontFamily = 'sans-serif'
    ..style.fontSize = '18px'
    ..style.fontWeight = '700'
    ..style.textAlign = 'center';

  final ack = web.HTMLDivElement()
    ..textContent = 'Point camera at each GradeFlow QR label'
    ..style.color = '#93c5fd'
    ..style.fontFamily = 'sans-serif'
    ..style.fontSize = '14px'
    ..style.fontWeight = '600'
    ..style.textAlign = 'center';

  final frameBox = web.HTMLDivElement()
    ..style.position = 'relative'
    ..style.width = 'min(92vw, 420px)'
    ..style.aspectRatio = '4 / 3'
    ..style.borderRadius = '16px'
    ..style.overflow = 'hidden'
    ..style.border = '2px solid rgba(56, 189, 248, 0.85)'
    ..style.background = '#000000';

  final video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..style.width = '100%'
    ..style.height = '100%'
    ..style.objectFit = 'cover';
  video.setAttribute('playsinline', 'true');
  video.srcObject = stream;

  final guide = web.HTMLDivElement()
    ..style.position = 'absolute'
    ..style.left = '20%'
    ..style.top = '18%'
    ..style.width = '60%'
    ..style.height = '64%'
    ..style.border = '2px dashed rgba(255, 255, 255, 0.85)'
    ..style.borderRadius = '12px'
    ..style.pointerEvents = 'none';

  frameBox.append(video);
  frameBox.append(guide);

  final actions = web.HTMLDivElement()
    ..style.display = 'flex'
    ..style.gap = '12px'
    ..style.flexWrap = 'wrap'
    ..style.justifyContent = 'center';

  final doneBtn = web.HTMLButtonElement()
    ..textContent = 'Done (${scanned.length})'
    ..style.padding = '10px 18px'
    ..style.borderRadius = '10px'
    ..style.border = 'none'
    ..style.background = '#0d9488'
    ..style.color = '#ffffff'
    ..style.fontSize = '14px'
    ..style.fontWeight = '700'
    ..style.cursor = 'pointer';

  final cancelBtn = web.HTMLButtonElement()
    ..textContent = 'Close'
    ..style.padding = '10px 18px'
    ..style.borderRadius = '10px'
    ..style.border = '1px solid rgba(255,255,255,0.35)'
    ..style.background = 'rgba(255,255,255,0.12)'
    ..style.color = '#ffffff'
    ..style.fontSize = '14px'
    ..style.fontWeight = '600'
    ..style.cursor = 'pointer';

  actions.append(doneBtn);
  actions.append(cancelBtn);
  overlay.append(prompt);
  overlay.append(ack);
  overlay.append(frameBox);
  overlay.append(actions);
  body.append(overlay);

  final completer = Completer<List<String>>();
  Timer? scanTimer;
  var decodingFrame = false;

  void finish() {
    scanTimer?.cancel();
    if (!completer.isCompleted) {
      completer.complete(List<String>.from(scanned));
    }
  }

  final onDone = ((web.Event _) => finish()).toJS;
  final onCancel = ((web.Event _) => finish()).toJS;
  doneBtn.addEventListener('click', onDone);
  cancelBtn.addEventListener('click', onCancel);

  void accept(String id) {
    if (seen.add(id)) {
      scanned.add(id);
      prompt.textContent = '${scanned.length} of $targetCount scanned';
      doneBtn.textContent = 'Done (${scanned.length})';
      ack.textContent = 'Accepted $id (${scanned.length} of $targetCount)';
      ack.style.color = '#4ade80';
      if (scanned.length >= targetCount) {
        finish();
      }
    } else {
      ack.textContent = 'Already scanned $id (counted once)';
      ack.style.color = '#fbbf24';
    }
  }

  try {
    await video.play().toDart;
    scanTimer = Timer.periodic(const Duration(milliseconds: 160), (_) async {
      if (completer.isCompleted || decodingFrame) return;
      if (video.videoWidth <= 0 || video.videoHeight <= 0) return;
      decodingFrame = true;
      try {
        for (final pass in const [(0.65, 720), (1.0, 960)]) {
          if (completer.isCompleted) break;
          final canvas = _renderVideoCrop(
            video,
            cropFraction: pass.$1,
            maxDimension: pass.$2,
          );
          if (canvas == null) continue;
          if (detector != null) {
            try {
              final codes = await _detectRawCodes(detector, canvas);
              final match = _matchCodes(codes);
              if (match?.deviceId != null) {
                accept(match!.deviceId!);
                return;
              }
            } catch (_) {}
          }
          if (_hasJsQr) {
            final decoded = _decodeCanvasWithJsQr(canvas);
            if (decoded != null) {
              final match = _matchCodes([decoded]);
              if (match?.deviceId != null) {
                accept(match!.deviceId!);
                return;
              }
            }
          }
        }
      } finally {
        decodingFrame = false;
      }
    });
    return await completer.future;
  } catch (_) {
    return List<String>.from(scanned);
  } finally {
    scanTimer?.cancel();
    doneBtn.removeEventListener('click', onDone);
    cancelBtn.removeEventListener('click', onCancel);
    final tracks = stream.getTracks().toDart;
    for (final track in tracks) {
      track.stop();
    }
    overlay.remove();
  }
}
