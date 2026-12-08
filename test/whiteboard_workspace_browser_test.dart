@TestOn('browser')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/platform/teaching_studio_navigation.dart';
import 'package:web/web.dart' as web;

void main() {
  testWidgets('embedded editor stays mounted until account changes',
      (tester) async {
    updateTeachingStudioSessionOwner('synthetic-teacher');
    addTearDown(() => updateTeachingStudioSessionOwner(null));
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));
    Widget studio() => Center(
            child: SizedBox(
          width: 500,
          height: 300,
          child:
              buildEmbeddedTeachingStudioFrame(uri: Uri.parse('about:blank')),
        ));
    const selector = 'iframe[title="Whiteboard and PDF"]';
    await tester.pumpWidget(host(studio()));
    await tester.pump();
    final frame = web.document.querySelector(selector) as web.HTMLIFrameElement;
    expect(frame.style.visibility, 'visible');
    frame.contentDocument!.documentElement!
        .setAttribute('data-lesson', 'draft');
    await tester.pumpWidget(host(const Text('Planner')));
    expect(frame.style.visibility, 'hidden');
    expect(frame.getAttribute('inert'), isNotNull);
    expect(frame.isConnected, isTrue);
    await tester.pumpWidget(host(studio()));
    await tester.pump();
    expect(web.document.querySelectorAll(selector).length, 1);
    expect(frame.style.visibility, 'visible');
    expect(frame.contentDocument!.documentElement!.getAttribute('data-lesson'),
        'draft');
    updateTeachingStudioSessionOwner('different-synthetic-teacher');
    expect(frame.isConnected, isFalse);
  });
}
