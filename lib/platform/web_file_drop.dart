import 'dart:typed_data';

import 'web_file_drop_stub.dart'
    if (dart.library.js_interop) 'web_file_drop_web.dart';

class DroppedLocalFile {
  const DroppedLocalFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

typedef DroppedFileCallback = void Function(DroppedLocalFile file);
typedef DragStateCallback = void Function(bool isDragging);

/// Registers document-level drag-and-drop listeners on web and returns a
/// dispose function. No-op on non-web platforms.
void Function() registerBrowserFileDrop({
  required DroppedFileCallback onFileDropped,
  DragStateCallback? onDragStateChanged,
}) =>
    registerPlatformFileDrop(
      onFileDropped: onFileDropped,
      onDragStateChanged: onDragStateChanged,
    );
