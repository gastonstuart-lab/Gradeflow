import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/personal_link_editor.dart';
import 'package:gradeflow/models/personal_link_library.dart';

const _link = PersonalLink(
  id: 'custom-web',
  name: 'Synthetic shortcut',
  category: 'Web',
  image:
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwzO4BAAIpATkfxV4KAAAAAElFTkSuQmCC',
);

class _HomeClockHarness extends StatefulWidget {
  const _HomeClockHarness();

  @override
  State<_HomeClockHarness> createState() => _HomeClockHarnessState();
}

class _HomeClockHarnessState extends State<_HomeClockHarness> {
  late final Timer _timer;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      setState(() => _tick++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text('Timetable refresh $_tick'),
          PersonalLinkSymbol(_link.copy()),
        ],
      );
}

void main() {
  testWidgets('custom shortcut keeps its decoded source over two clock ticks', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: _HomeClockHarness()));
    final image = tester.widget<Image>(find.byType(Image)).image;

    for (var tick = 1; tick <= 2; tick++) {
      await tester.pump(const Duration(seconds: 15));
      expect(find.text('Timetable refresh $tick'), findsOneWidget);
      expect(tester.widget<Image>(find.byType(Image)).image, same(image));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
