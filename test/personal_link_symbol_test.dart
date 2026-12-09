import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/personal_link_editor.dart';
import 'package:gradeflow/models/personal_link_library.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwzO4BAAIpATkfxV4KAAAAAElFTkSuQmCC';

void main() {
  testWidgets('an unchanged shortcut keeps its image provider across redraws', (
    tester,
  ) async {
    const link = PersonalLink(
      id: 'custom',
      name: 'Example',
      category: 'Web',
      image: _png,
    );

    Future<void> render(PersonalLink item) => tester.pumpWidget(
      MaterialApp(home: Center(child: PersonalLinkSymbol(item))),
    );
    Image displayed() => tester.widget<Image>(find.byType(Image));

    await render(link);
    final original = displayed().image;
    expect(original, isA<MemoryImage>());
    await render(link.copy(name: 'Example renamed'));
    expect(displayed().image, same(original));
    await render(link.copy(fillImage: true));
    expect(displayed().image, same(original));
    expect(displayed().fit, BoxFit.cover);
    await render(
      link.copy(
        image:
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOILsgGAAJgATfahbrCAAAAAElFTkSuQmCC',
      ),
    );
    expect(displayed().image, isNot(same(original)));
    await render(link.copy(clearImage: true));
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.link), findsOneWidget);
  });

  testWidgets('malformed saved shortcut image falls back to its icon', (
    tester,
  ) async {
    const link = PersonalLink(
      id: 'custom',
      name: 'Example',
      category: 'Web',
      icon: 'book',
      image: 'not valid base64!',
    );
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: PersonalLinkSymbol(link))),
    );
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
  });
}
