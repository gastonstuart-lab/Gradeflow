import 'dart:ui_web' as ui;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

bool openTeachingStudio(Uri uri) {
  // Replace the transit route so browser Back returns to the originating page.
  web.window.location.replace(uri.toString());
  return true;
}

Widget? buildEmbeddedTeachingStudioFrame({required Uri uri, Key? key}) {
  return _EmbeddedTeachingStudioFrame(key: key, uri: uri);
}

class _EmbeddedTeachingStudioFrame extends StatefulWidget {
  const _EmbeddedTeachingStudioFrame({super.key, required this.uri});

  final Uri uri;

  @override
  State<_EmbeddedTeachingStudioFrame> createState() =>
      _EmbeddedTeachingStudioFrameState();
}

class _EmbeddedTeachingStudioFrameState
    extends State<_EmbeddedTeachingStudioFrame> {
  late final String _viewType;
  web.HTMLIFrameElement? _iframe;

  @override
  void initState() {
    super.initState();
    _viewType =
        'teaching-studio-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
    ui.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final iframe = web.HTMLIFrameElement()
        ..src = widget.uri.toString()
        ..title = 'GradeFlow Teaching Studio'
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..allow = 'clipboard-read; clipboard-write';
      _iframe = iframe;
      return iframe;
    });
  }

  @override
  void didUpdateWidget(covariant _EmbeddedTeachingStudioFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri.toString() != widget.uri.toString()) {
      _iframe?.src = widget.uri.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
