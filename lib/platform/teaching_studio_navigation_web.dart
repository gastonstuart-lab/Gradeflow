import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

bool openTeachingStudio(Uri uri) {
  web.window.location.replace(uri.toString());
  return true;
}

// Moving or unmounting a DOM iframe reloads its documents. Keep each class's
// private Studio in this tab, and only move its viewport, never its DOM node.
final _frames = <String, web.HTMLIFrameElement>{};
// Retiring routes must not hide a retained frame claimed by the new route.
final _frameOwners = <web.HTMLIFrameElement, Object>{};
String? _sessionOwner;

final _warnBeforeClosing = ((web.BeforeUnloadEvent event) {
  for (final frame in _frames.values) {
    if (frame.contentDocument?.documentElement?.getAttribute(
          'data-gradeflow-has-work',
        ) ==
        'true') {
      event.preventDefault();
      event.returnValue = '';
      return;
    }
  }
}).toJS;

void updateTeachingStudioSessionOwner(String? owner) {
  if (_sessionOwner == owner) return;
  for (final frame in _frames.values) {
    frame.remove();
  }
  _frames.clear();
  _frameOwners.clear();
  web.window.removeEventListener('beforeunload', _warnBeforeClosing);
  _sessionOwner = owner;
}

Widget? buildEmbeddedTeachingStudioFrame({
  required Uri uri,
  Key? key,
  bool visible = true,
  bool dark = false,
}) => _EmbeddedTeachingStudioFrame(
  key: key,
  uri: uri,
  visible: visible,
  dark: dark,
);

class _EmbeddedTeachingStudioFrame extends StatefulWidget {
  const _EmbeddedTeachingStudioFrame({
    super.key,
    required this.uri,
    required this.visible,
    required this.dark,
  });

  final Uri uri;
  final bool visible;
  final bool dark;

  @override
  State<_EmbeddedTeachingStudioFrame> createState() =>
      _EmbeddedTeachingStudioFrameState();
}

class _EmbeddedTeachingStudioFrameState
    extends State<_EmbeddedTeachingStudioFrame> {
  web.HTMLIFrameElement? _frame;
  bool _layoutQueued = false;

  void _hide() {
    final frame = _frame;
    if (frame == null || !identical(_frameOwners[frame], this)) return;
    _frameOwners.remove(frame);
    frame.style.visibility = 'hidden';
    frame.style.pointerEvents = 'none';
    frame.setAttribute('inert', '');
  }

  void _positionAfterFrame() {
    if (_layoutQueued) return;
    _layoutQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutQueued = false;
      if (!mounted || !widget.visible || _sessionOwner == null) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final offset = box.localToGlobal(Offset.zero);
      if (!offset.isFinite || box.size.isEmpty) return;
      final key = widget.uri.toString();
      final frame = _frames.putIfAbsent(key, () {
        final body = web.document.body!;
        final created = web.HTMLIFrameElement()
          ..src = key
          ..title = 'Whiteboard and PDF'
          ..allow = 'clipboard-read; clipboard-write; fullscreen'
          ..setAttribute(
            'style',
            'position:fixed;z-index:2;border:0;background:transparent;'
                'visibility:hidden;pointer-events:none',
          );
        body.appendChild(created);
        web.window.addEventListener('beforeunload', _warnBeforeClosing);
        return created;
      });
      _frame = frame;
      _frameOwners[frame] = this;
      frame.style
        ..left = '${offset.dx}px'
        ..top = '${offset.dy}px'
        ..width = '${box.size.width}px'
        ..height = '${box.size.height}px'
        ..colorScheme = widget.dark ? 'dark' : 'light'
        ..visibility = 'visible'
        ..pointerEvents = 'auto';
      frame.removeAttribute('inert');
    });
  }

  @override
  void didUpdateWidget(covariant _EmbeddedTeachingStudioFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri) {
      _hide();
      _frame = null;
    }
    if (!widget.visible) _hide();
    if (widget.visible) _positionAfterFrame();
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) _hide();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (widget.visible) _positionAfterFrame();
        return const SizedBox.expand();
      },
    );
  }
}
