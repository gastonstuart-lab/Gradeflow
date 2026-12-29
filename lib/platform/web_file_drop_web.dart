import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'web_file_drop.dart';

void Function() registerPlatformFileDrop({
  required DroppedFileCallback onFileDropped,
  DragStateCallback? onDragStateChanged,
}) {
  var dragDepth = 0;

  void handleDragEnter(web.Event event) {
    event.preventDefault();
    dragDepth++;
    if (dragDepth == 1) onDragStateChanged?.call(true);
  }

  void handleDragOver(web.Event event) {
    event.preventDefault();
  }

  void handleDragLeave(web.Event event) {
    event.preventDefault();
    if (dragDepth > 0) dragDepth--;
    if (dragDepth == 0) onDragStateChanged?.call(false);
  }

  void handleDrop(web.Event event) {
    event.preventDefault();
    dragDepth = 0;
    onDragStateChanged?.call(false);
    final dragEvent = event as web.DragEvent;
    final files = dragEvent.dataTransfer?.files;
    if (files == null || files.length == 0) return;
    final file = files.item(0);
    if (file == null) return;
    final name = file.name;
    file.arrayBuffer().toDart.then((buffer) {
      final bytes = Uint8List.view(buffer.toDart);
      if (bytes.isNotEmpty) {
        onFileDropped(DroppedLocalFile(name: name, bytes: bytes));
      }
    }).catchError((_) {});
  }

  final enterJs = handleDragEnter.toJS;
  final overJs = handleDragOver.toJS;
  final leaveJs = handleDragLeave.toJS;
  final dropJs = handleDrop.toJS;

  web.document.addEventListener('dragenter', enterJs);
  web.document.addEventListener('dragover', overJs);
  web.document.addEventListener('dragleave', leaveJs);
  web.document.addEventListener('drop', dropJs);

  return () {
    web.document.removeEventListener('dragenter', enterJs);
    web.document.removeEventListener('dragover', overJs);
    web.document.removeEventListener('dragleave', leaveJs);
    web.document.removeEventListener('drop', dropJs);
  };
}
