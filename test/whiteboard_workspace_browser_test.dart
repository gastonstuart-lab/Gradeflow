@TestOn('browser')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/platform/teaching_studio_navigation.dart';
import 'package:web/web.dart' as web;

void main() {
  test('embedded Studio URI is release scoped without changing class identity', () {
    final base = Uri.parse('https://example.test/os/home');
    final uri = embeddedTeachingStudioUri(base, classId: ' class-1 ');
    expect(uri.path, '/teaching-studio/');
    expect(uri.queryParameters, {
      'workspace': '1',
      'release': teachingStudioRelease,
      'classId': 'class-1',
    });
    expect(embeddedTeachingStudioUri(base).queryParameters.containsKey('classId'), isFalse);
    expect(teachingStudioRelease, isNotEmpty);
  });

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

  testWidgets('retiring route cannot hide a frame claimed by the next route',
      (tester) async {
    updateTeachingStudioSessionOwner('synthetic-teacher');
    addTearDown(() => updateTeachingStudioSessionOwner(null));
    final uri = Uri.parse('about:blank');
    Widget host({required bool oldRoute, required bool newRoute}) =>
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                if (oldRoute)
                  Center(
                    key: const ValueKey('old-route'),
                    child: SizedBox(
                      width: 400,
                      height: 300,
                      child: buildEmbeddedTeachingStudioFrame(uri: uri),
                    ),
                  ),
                if (newRoute)
                  Center(
                    key: const ValueKey('new-route'),
                    child: SizedBox(
                      width: 500,
                      height: 300,
                      child: buildEmbeddedTeachingStudioFrame(uri: uri),
                    ),
                  ),
              ],
            ),
          ),
        );
    const selector = 'iframe[title="Whiteboard and PDF"]';
    await tester.pumpWidget(host(oldRoute: true, newRoute: false));
    await tester.pump();
    final frame = web.document.querySelector(selector) as web.HTMLIFrameElement;
    frame.contentDocument!.documentElement!.setAttribute('data-lesson', 'draft');
    await tester.pumpWidget(host(oldRoute: true, newRoute: true));
    await tester.pump();
    await tester.pumpWidget(host(oldRoute: false, newRoute: true));
    await tester.pump();
    expect(web.document.querySelectorAll(selector).length, 1);
    expect(frame.style.visibility, 'visible');
    expect(frame.getAttribute('inert'), isNull);
    expect(frame.contentDocument!.documentElement!.getAttribute('data-lesson'), 'draft');
  });
}
