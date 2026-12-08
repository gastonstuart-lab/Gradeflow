import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/personal_link_shelf.dart';
import 'package:gradeflow/components/home/personal_link_editor.dart';
import 'package:gradeflow/models/personal_link_library.dart';
import 'package:gradeflow/repositories/personal_link_store.dart';
import 'package:gradeflow/services/personal_link_controller.dart';
import 'package:gradeflow/services/shortcut_image_dimensions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store implements PersonalLinkStore {
  final Map<String, Map<String, dynamic>> documents = {};
  bool fail = false;
  Completer<PersonalLinkLibrary>? pending;
  @override
  Future<PersonalLinkLibrary> load(String owner) async => pending != null
      ? pending!.future
      : documents[owner] == null
          ? PersonalLinkLibrary.initial()
          : PersonalLinkLibrary.fromJson(
              jsonDecode(jsonEncode(documents[owner])) as Map<String, dynamic>,
              owner);
  @override
  Future<PersonalLinkLibrary> save(
      String owner, PersonalLinkLibrary next) async {
    if (fail) throw StateError('Synthetic failed save');
    if ((await load(owner)).revision != next.revision)
      throw const LinkLibraryConflict();
    final saved = next.copy(revision: next.revision + 1);
    documents[owner] = saved.toJson(owner);
    return saved;
  }
}

const _link = PersonalLink(
    id: 'synthetic-link',
    name: 'Lesson resources',
    category: 'My links',
    url: 'https://example.invalid/lessons',
    icon: 'book');

void personalLinkRegressionTests() {
  group('personal shortcut library', () {
    testWidgets(
        'adding a link still works after the My links category was removed',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: PersonalLinkEditor(
                  categories: ['School', 'Uncategorised']))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Uncategorised'), findsOneWidget);
    });
    test(
        'raster header bounds reject truncated or oversized images before decoding',
        () {
      for (final bytes in [
        <int>[],
        [137, 80, 78, 71],
        [255, 216, 255],
        [82, 73, 70, 70]
      ]) {
        expect(() => shortcutImageDimensions(Uint8List.fromList(bytes)),
            throwsFormatException);
      }
      final png = Uint8List.fromList([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0
      ]);
      final data = ByteData.sublistView(png);
      data.setUint32(16, 100000);
      data.setUint32(20, 100000);
      expect(() => shortcutImageDimensions(png), throwsFormatException);
      data.setUint32(16, 200);
      data.setUint32(20, 100);
      expect(shortcutImageDimensions(png), (200, 100));
      final jpeg =
          Uint8List.fromList([255, 216, 255, 192, 0, 7, 8, 0, 100, 0, 200]);
      expect(shortcutImageDimensions(jpeg), (200, 100));
      final webp = Uint8List(30);
      webp.setRange(0, 4, [82, 73, 70, 70]);
      webp.setRange(8, 16, [87, 69, 66, 80, 86, 80, 56, 88]);
      ByteData.sublistView(webp).setUint32(16, 10, Endian.little);
      webp[24] = 199;
      webp[27] = 99;
      expect(shortcutImageDimensions(webp), (200, 100));
    });
    test(
        'safe URLs, duplicate addresses, future schemas and owner mismatch fail closed',
        () {
      for (final bad in [
        'javascript:alert(1)',
        'data:text/html,x',
        'file:///x',
        'https://user:secret@example.invalid',
        'https://example.invalid/has space'
      ]) {
        expect(() => PersonalLinkLibrary.website(bad), throwsFormatException);
      }
      expect(PersonalLinkLibrary.websiteInput(' www.google.com '),
          Uri.parse('https://www.google.com'));
      expect(PersonalLinkLibrary.websiteInput('example.invalid/lessons?q=1'),
          Uri.parse('https://example.invalid/lessons?q=1'));
      expect(PersonalLinkLibrary.websiteInput('http://example.invalid'),
          Uri.parse('http://example.invalid'));
      for (final rejected in [
        'ftp://example.invalid',
        '//example.invalid',
        'javascript:alert(1)',
        'example.invalid:bad',
        'example.invalid:123@another.invalid',
        'example.invalid/has space',
      ]) {
        expect(() => PersonalLinkLibrary.websiteInput(rejected),
            throwsFormatException);
      }

      final b = PersonalLinkLibrary.initial().copy();
      b.links.add(_link);
      b.links.add(const PersonalLink(
          id: 'duplicate',
          name: 'Duplicate',
          category: 'My links',
          url: 'https://example.invalid/lessons#chapter'));
      expect(() => b.validate('owner'), throwsFormatException);
      final valid = PersonalLinkLibrary.initial().toJson('owner');
      expect(() => PersonalLinkLibrary.fromJson(valid, 'other'),
          throwsFormatException);
      valid['schema'] = 2;
      expect(() => PersonalLinkLibrary.fromJson(valid, 'owner'),
          throwsFormatException);
    });
    test(
        'fresh device restores image, categories, pinning and order, with other owners isolated',
        () async {
      final store = _Store(),
          a = PersonalLinkController('a', _Store(), isCurrent: () => true);
      final c = PersonalLinkController('owner', store, isCurrent: () => true);
      addTearDown(c.dispose);
      addTearDown(a.dispose);
      await c.load();
      expect(
          await c.change((b) {
            b.links.insert(
                0, _link.copy(image: base64Encode([1, 2, 3]), fillImage: true));
            b.categories.add('English');
          }),
          isTrue);
      expect(await c.pin(c.book.links[1]), isTrue);
      final otherDevice = await store.load('owner');
      expect(otherDevice.links.first.id, _link.id);
      expect(otherDevice.links.first.fillImage, isTrue);
      expect(otherDevice.links.first.image, base64Encode([1, 2, 3]));
      expect(otherDevice.categories, contains('English'));
      expect(otherDevice.links[1].pinned, isFalse);
      expect((await store.load('other')).links.any((x) => x.id == _link.id),
          isFalse);
    });
    test('stale devices cannot overwrite; reload enables an explicit new edit',
        () async {
      final store = _Store();
      final first =
              PersonalLinkController('owner', store, isCurrent: () => true),
          second =
              PersonalLinkController('owner', store, isCurrent: () => true);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await first.load();
      await second.load();
      expect(await first.change((b) => b.links.add(_link)), isTrue);
      expect(await second.move('tool:grades', 2), isFalse);
      expect(second.error, contains('another device'));
      expect((await store.load('owner')).links, hasLength(7));
      await second.load();
      expect(await second.move('tool:grades', 2), isTrue);
      expect((await store.load('owner')).links[2].id, 'tool:grades');
    });
    test(
        'failed writes retain confirmed state; unpin, delete and undo have separate effects',
        () async {
      final store = _Store(),
          c = PersonalLinkController('owner', _Store(), isCurrent: () => true);
      addTearDown(c.dispose);
      final ctrl =
          PersonalLinkController('owner', store, isCurrent: () => true);
      addTearDown(ctrl.dispose);
      await ctrl.load();
      await ctrl.change((b) => b.links.add(_link));
      store.fail = true;
      expect(await ctrl.remove(_link), isFalse);
      expect(ctrl.book.links, contains(_link));
      store.fail = false;
      await ctrl.load();
      final x = ctrl.book.links.last;
      await ctrl.pin(x);
      expect(ctrl.book.links.last.pinned, isFalse);
      await ctrl.remove(x);
      expect(ctrl.book.links.any((x) => x.id == _link.id), isFalse);
      expect(await ctrl.undo(), isTrue);
      expect(ctrl.book.links.last.id, _link.id);
      expect(ctrl.book.links.last.pinned, isFalse);
      expect(await ctrl.remove(ctrl.book.links.first), isFalse);
      expect(ctrl.book.links, hasLength(7));
    });
    test(
        'account change prevents later mutations and an interrupted load is not applied',
        () async {
      var current = true;
      final store = _Store();
      final ctrl =
          PersonalLinkController('owner', store, isCurrent: () => current);
      addTearDown(ctrl.dispose);
      await ctrl.load();
      store.pending = Completer<PersonalLinkLibrary>();
      final flight = ctrl.load();
      current = false;
      store.pending!
          .complete(PersonalLinkLibrary.initial().copy()..links.add(_link));
      await flight;
      expect(ctrl.book.links.any((x) => x.id == _link.id), isFalse);
      expect(await ctrl.change((b) => b.links.add(_link)), isFalse);
      expect(store.documents, isEmpty);
    });
    test('preview local persistence is scoped and rejects a stale revision',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalPersonalLinkStore();
      final before = await store.load('owner');
      final next = before.copy()..links.add(_link);
      await store.save('owner', next);
      expect(
          (await LocalPersonalLinkStore().load('owner')).links, hasLength(7));
      expect((await store.load('other')).links, hasLength(6));
      await expectLater(
          store.save('owner', before), throwsA(isA<LinkLibraryConflict>()));
    });
    test(
        'raster thumbnail is bounded and keeps a non-square image aspect ratio',
        () async {
      final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
      canvas.drawRect(
          const Rect.fromLTWH(0, 0, 200, 100), Paint()..color = Colors.teal);
      final picture = recorder.endRecording(),
          image = await picture.toImage(200, 100);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final result = await shortcutThumbnail(bytes!.buffer.asUint8List());
      final codec = await ui.instantiateImageCodec(base64Decode(result)),
          frame = await codec.getNextFrame();
      expect(frame.image.width, 96);
      expect(frame.image.height, 48);
      frame.image.dispose();
      codec.dispose();
      image.dispose();
      picture.dispose();
    });
    testWidgets(
        'duplicate website offers the existing link without losing the form',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => showDialog<PersonalLink>(
                          context: context,
                          builder: (_) => const PersonalLinkEditor(
                              categories: ['My links'],
                              existingLinks: [_link])),
                      child: const Text('New link'))))));
      await tester.tap(find.text('New link'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Website address'),
          'example.invalid/lessons#chapter');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Name'), 'Second name');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add link'));
      await tester.tap(find.widgetWithText(FilledButton, 'Add link'));
      await tester.pumpAndSettle();
      expect(find.text('Pin existing Lesson resources'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Name'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
        'shelf move buttons and pointer drag retain their confirmed order',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c =
          PersonalLinkController('owner', _Store(), isCurrent: () => true);
      addTearDown(c.dispose);
      await c.load();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PersonalLinkShelf(
                  controller: c,
                  actions: {'grades': () {}, 'students': () {}}))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Unpin'), findsOneWidget);
      await tester.tap(find.byTooltip('Move right'));
      await tester.pumpAndSettle();
      expect(c.book.links[1].id, 'tool:grades');
      final start = tester.getCenter(find.text('Students').first),
          end = tester.getCenter(find.text('Whiteboard & PDF').first);
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.moveTo(end);
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(c.book.links[2].id, 'tool:students');
      expect(tester.takeException(), isNull);
    });
    testWidgets(
        'category rename and removal preserve links and undo restores the category',
        (tester) async {
      final c =
          PersonalLinkController('owner', _Store(), isCurrent: () => true);
      addTearDown(c.dispose);
      await c.load();
      await c.change((b) {
        b.categories.add('English');
        b.links.add(_link.copy(category: 'English'));
      });
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: PersonalLinkShelf(controller: c, actions: {}))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('All links'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage English'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Category name'), 'Reading');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(c.book.links.last.category, 'Reading');
      await tester.tap(find.byTooltip('Manage Reading'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove category · keep links'));
      await tester.pumpAndSettle();
      expect(c.book.links.last.category, 'Uncategorised');
      expect(c.book.links, hasLength(7));
      expect(await c.undo(), isTrue);
      await tester.pumpAndSettle();
      expect(c.book.links.last.category, 'Reading');
      expect(tester.takeException(), isNull);
    });
    for (final dimensions in [const Size(1200, 800), const Size(360, 800)]) {
      testWidgets(
          'clean library, selected-link actions, add and reload at $dimensions',
          (tester) async {
        tester.view.physicalSize = dimensions;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = _Store(),
            ctrl = PersonalLinkController('owner', _Store(),
                isCurrent: () => true);
        final c = PersonalLinkController('owner', store, isCurrent: () => true);
        addTearDown(c.dispose);
        addTearDown(ctrl.dispose);
        await c.load();
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Align(
                    alignment: Alignment.topCenter,
                    child: PersonalLinkShelf(
                        controller: c,
                        actions: {'grades': () {}, 'students': () {}})))));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('All links'));
        await tester.pumpAndSettle();
        final filter = find.byKey(const ValueKey('link-library-filter'));
        expect(filter, findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pinned').last);
        await tester.pumpAndSettle();
        expect(tester.widget<DropdownButton<String>>(filter).value, 'Pinned');
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await tester.tap(find.text('All categories').last);
        await tester.pumpAndSettle();

        expect(find.text('Unpin from shelf'), findsNothing);
        await tester.tap(find.text('Manage'));
        await tester.pumpAndSettle();
        expect(find.text('Select a link to manage'), findsOneWidget);
        await tester.tap(find.text('Grades').last);
        await tester.pumpAndSettle();
        expect(find.text('Unpin from shelf'), findsOneWidget);
        await tester.tap(find.text('Unpin from shelf'));
        await tester.pumpAndSettle();
        expect(find.text('Pin to shelf'), findsOneWidget);
        expect(c.book.links.first.pinned, isFalse);
        await tester.tap(find.byTooltip('Close library'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Add link'));
        await tester.pumpAndSettle();
        await tester.enterText(
            find.widgetWithText(TextFormField, 'Website address'),
            'example.invalid/lesson');
        await tester.enterText(
            find.widgetWithText(TextFormField, 'Name'), 'My lesson');
        await tester
            .ensureVisible(find.widgetWithText(FilledButton, 'Add link'));
        await tester.tap(find.widgetWithText(FilledButton, 'Add link'));
        await tester.pumpAndSettle();
        expect(c.book.links.first.name, 'My lesson');
        expect(c.book.links.first.url, 'https://example.invalid/lesson');
        await c.load();
        await tester.pumpAndSettle();
        expect(c.book.links.first.name, 'My lesson');
        expect(c.book.links.first.url, 'https://example.invalid/lesson');
        expect(tester.takeException(), isNull);
      });
    }
  });
}
