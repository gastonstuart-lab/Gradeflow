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
  external web.DOMRectReadOnly get boundingBox;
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
  external _QrLocation get location;
}

extension type _QrLocation._(JSObject _) implements JSObject {
  external _QrPoint get topLeftCorner;
  external _QrPoint get bottomRightCorner;
}

extension type _QrPoint._(JSObject _) implements JSObject {
  external double get x;
  external double get y;
}

class _CaptureOutcome {
  const _CaptureOutcome({this.file, this.cancelled = false});
  final web.File? file;
  final bool cancelled;
}

enum _LiveChoice { photoFallback, cancelled }

web.AudioContext? _sharedScanAudio;

web.AudioContext? _prepareScanAudio() {
  try {
    var context = _sharedScanAudio;
    if (context == null || context.state == 'closed') {
      context = web.AudioContext();
      _sharedScanAudio = context;
    }
    // Resume and prime with a 1-sample silent buffer while user activation is
    // active so mobile browsers unlock audio even if getUserMedia prompts.
    unawaited(context.resume().toDart.then<void>((_) {}, onError: (_) {}));
    try {
      final silent = context.createBuffer(1, 1, 22050);
      final source = context.createBufferSource();
      source.buffer = silent;
      source.connect(context.destination);
      source.start(0);
    } catch (_) {}
    return context;
  } catch (_) {
    return null;
  }
}

void _resumeScanAudio(web.AudioContext? context) {
  if (context == null || context.state == 'closed' || context.state == 'running') {
    return;
  }
  unawaited(context.resume().toDart.then<void>((_) {}, onError: (_) {}));
}

void _playScanTone(web.AudioContext context) {
  try {
    final now = context.currentTime;
    final tone = context.createOscillator();
    final volume = context.createGain();
    tone.type = 'sine';
    tone.frequency.setValueAtTime(880, now);
    volume.gain.setValueAtTime(0.18, now);
    volume.gain.exponentialRampToValueAtTime(0.001, now + 0.12);
    tone.connect(volume);
    volume.connect(context.destination);
    tone.start(now);
    tone.stop(now + 0.12);
  } catch (_) {}
}

void _confirmScanFeedback(web.AudioContext? context) {
  try {
    web.window.navigator.vibrate(55.toJS);
  } catch (_) {}
  if (context == null || context.state == 'closed') return;
  if (context.state == 'running') {
    _playScanTone(context);
    return;
  }
  unawaited(
    context.resume().toDart.then<void>(
      (_) {
        if (context.state == 'running') {
          _playScanTone(context);
        }
      },
      onError: (_) {},
    ),
  );
}

bool get _hasBarcodeDetector => _barcodeDetectorGlobal != null;
bool get _hasJsQr => _jsQrGlobal != null;

_Detector? _tryCreateQrDetector() {
  if (!_hasBarcodeDetector) return null;
  try {
    return _Detector({
      'formats': ['qr_code']
    }.jsify()!);
  } catch (_) {
    try {
      return _Detector();
    } catch (_) {
      return null;
    }
  }
}

Future<List<String>> _detectRawCodes(
    _Detector detector, JSObject source) async {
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
    final id = trimmed.startsWith('GF-EQ:')
        ? trimmed.substring(6)
        : parseEquipmentQrPayload(trimmed);
    if (id != null && RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id)) {
      return EquipmentLabelScanResult(
        status: EquipmentScanStatus.success,
        rawValue: trimmed,
        deviceId: id,
      );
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

String? _decodeCanvasWithJsQr(
  web.HTMLCanvasElement canvas, {
  bool requireCenter = false,
}) {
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
  if (result != null && requireCenter) {
    final left = result.location.topLeftCorner;
    final right = result.location.bottomRightCorner;
    if (!equipmentQrIsCentered(
      (left.x + right.x) / (2 * canvas.width),
      (left.y + right.y) / (2 * canvas.height),
    )) {
      return null;
    }
  }
  final value = result?.data?.trim();
  return value == null || value.isEmpty ? null : value;
}

Future<EquipmentLabelScanResult?> _tryLiveStreamScan(
    _Detector? detector) async {
  final body = web.document.body;
  if (body == null) return null;

  final audio = _prepareScanAudio();

  final web.MediaStream stream;
  try {
    final constraints = web.MediaStreamConstraints(
      video: {
        'facingMode': {'ideal': 'environment'},
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      }.jsify()!,
    );
    stream = await web.window.navigator.mediaDevices
        .getUserMedia(constraints)
        .toDart;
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
    _resumeScanAudio(audio);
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
                _confirmScanFeedback(audio);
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
                _confirmScanFeedback(audio);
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
  bool Function(String id)? acceptsDevice,
}) async {
  final scanned = <String>[...initialScanned];
  final seen = <String>{...initialScanned};
  final detector = _tryCreateQrDetector();
  if (detector == null && !_hasJsQr) {
    throw StateError('No QR decoder available');
  }

  final body = web.document.body;
  if (body == null) return scanned;

  final audio = _prepareScanAudio();

  final web.MediaStream stream;
  try {
    final constraints = web.MediaStreamConstraints(
      video: {
        'facingMode': {'ideal': 'environment'},
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      }.jsify()!,
    );
    stream = await web.window.navigator.mediaDevices
        .getUserMedia(constraints)
        .toDart;
  } catch (_) {
    rethrow;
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
    ..style.gap = '12px'
    ..style.overflowY = 'auto';

  final prompt = web.HTMLDivElement()
    ..textContent = '${scanned.length} of $targetCount scanned'
    ..style.color = '#ffffff'
    ..style.fontFamily = 'sans-serif'
    ..style.fontSize = '18px'
    ..style.fontWeight = '700'
    ..style.textAlign = 'center';

  final ack = web.HTMLDivElement()
    ..textContent = 'Centre one QR label inside the box and hold steady'
    ..style.color = '#93c5fd'
    ..style.fontFamily = 'sans-serif'
    ..style.fontSize = '14px'
    ..style.fontWeight = '600'
    ..style.textAlign = 'center';

  const cropFraction = 0.42;
  final frameBox = web.HTMLDivElement()
    ..style.position = 'relative'
    ..style.width = 'min(92vw, 420px)'
    ..style.aspectRatio = '4 / 3'
    ..style.flexShrink = '0'
    ..style.borderRadius = '16px'
    ..style.overflow = 'hidden'
    ..style.border = '2px solid rgba(56, 189, 248, 0.85)'
    ..style.background = '#000000';

  final video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..style.width = '100%'
    ..style.height = '100%'
    ..style.objectFit = 'contain';
  video.setAttribute('playsinline', 'true');
  video.srcObject = stream;

  final guide = web.HTMLDivElement()
    ..style.position = 'absolute'
    ..style.left = '${(1 - cropFraction) * 50}%'
    ..style.top = '${(1 - cropFraction) * 50}%'
    ..style.width = '${cropFraction * 100}%'
    ..style.height = '${cropFraction * 100}%'
    ..style.boxSizing = 'border-box'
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
    ..textContent = 'Cancel'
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
  String? previousFrameId;

  void finish(List<String> result) {
    scanTimer?.cancel();
    if (!completer.isCompleted) {
      completer.complete(List<String>.of(result));
    }
  }

  final onDone = ((web.Event _) => finish(scanned)).toJS;
  final onCancel = ((web.Event _) => finish(initialScanned)).toJS;
  final onUnlockAudio = ((web.Event _) => _resumeScanAudio(audio)).toJS;
  doneBtn.addEventListener('click', onDone);
  cancelBtn.addEventListener('click', onCancel);
  overlay.addEventListener('pointerdown', onUnlockAudio);

  void accept(String id) {
    if (seen.contains(id)) {
      ack.textContent = 'Already scanned $id (counted once)';
      ack.style.color = '#fbbf24';
    } else if (acceptsDevice?.call(id) == false) {
      ack.textContent = '$id is not eligible for this list';
      ack.style.color = '#fbbf24';
    } else {
      seen.add(id);
      scanned.add(id);
      prompt.textContent = '${scanned.length} of $targetCount scanned';
      doneBtn.textContent = 'Done (${scanned.length})';
      ack.textContent = 'Accepted $id (${scanned.length} of $targetCount)';
      ack.style.color = '#4ade80';
      _confirmScanFeedback(audio);
    }
  }

  try {
    await video.play().toDart;
    _resumeScanAudio(audio);
    scanTimer = Timer.periodic(const Duration(milliseconds: 160), (_) async {
      if (completer.isCompleted ||
          decodingFrame ||
          scanned.length >= targetCount) return;
      if (video.videoWidth <= 0 || video.videoHeight <= 0) return;
      final aspectRatio = video.videoWidth / video.videoHeight;
      frameBox.style
        ..aspectRatio = '$aspectRatio'
        ..width = 'min(92vw, 420px, calc(44dvh * $aspectRatio))';
      decodingFrame = true;
      try {
        // Decode only the pixels shown inside the guide, including on browsers
        // that lack BarcodeDetector. Never fall back to the full camera frame.
        final canvas = _renderVideoCrop(video,
            cropFraction: cropFraction, maxDimension: 640);
        if (canvas == null) return;
        String? raw;
        if (detector != null) {
          final codes = await detector
              .detect(canvas)
              .toDart
              .then((matches) => matches.toDart, onError: (_) => <_Code>[]);
          if (codes.length > 1) {
            previousFrameId = null;
            ack.textContent = 'Move closer so only one label is inside the box';
            ack.style.color = '#fbbf24';
            return;
          }
          if (codes.length == 1) {
            final bounds = codes.single.boundingBox;
            if (equipmentQrIsCentered(
              (bounds.x + bounds.width / 2) / canvas.width,
              (bounds.y + bounds.height / 2) / canvas.height,
            )) {
              raw = codes.single.rawValue;
            }
          }
        }
        raw ??= _decodeCanvasWithJsQr(canvas, requireCenter: true);
        final id = raw == null ? null : _matchCodes([raw])?.deviceId;
        if (id != null && id == previousFrameId && !completer.isCompleted) {
          accept(id);
        }
        previousFrameId = id;
      } catch (_) {
        previousFrameId = null;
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
    overlay.removeEventListener('pointerdown', onUnlockAudio);
    final tracks = stream.getTracks().toDart;
    for (final track in tracks) {
      track.stop();
    }
    overlay.remove();
  }
}
