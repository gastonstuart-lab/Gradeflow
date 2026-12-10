import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/presenter_link_selection.dart';
import 'package:gradeflow/models/personal_link_library.dart';

void main() {
  const custom = PersonalLink(
    id: 'custom', name: 'Lesson slides', category: 'My links',
    url: 'https://example.invalid/slides', icon: 'book',
  );
  const unpinned = PersonalLink(
    id: 'unpinned', name: 'Quiz', category: 'My links',
    url: 'https://example.invalid/quiz', pinned: false,
  );
  PersonalLinkLibrary book() => PersonalLinkLibrary.initial().copy()
    ..links.addAll([custom, unpinned]);

  test('picker includes all shared personal links, pinned or not', () {
    final library = book();
    final eligible = presenterEligibleLinks(library);
    expect(eligible, containsAll([custom, unpinned]));
    expect(eligible.map((link) => link.id),
        isNot(contains('tool:grades')));
    expect(eligible.map((link) => link.id),
        isNot(contains('tool:students')));
  });

  test('new presenter defaults never expose pinned personal links', () {
    final ids = presenterVisibleLinks(book(), null).map((link) => link.id);
    expect(ids.toSet(), presenterDefaultLinkIds);
    expect(ids, isNot(contains('custom')));
    expect(ids, isNot(contains('tool:ied')));
  });

  test('explicit selection is independent and rejects private tool ids', () {
    final library = book();
    final selected = presenterVisibleLinks(library, {
      'unpinned', 'tool:studio', 'tool:grades', 'tool:students', 'deleted',
    });
    expect(selected.map((link) => link.id).toSet(),
        {'unpinned', 'tool:studio'});
    expect(library.links.firstWhere((link) => link.id == 'custom').pinned, true);
    expect(library.links.firstWhere((link) => link.id == 'unpinned').pinned, false);
    expect(presenterVisibleLinks(library, {}), isEmpty);
  });

  test('selected links retain shared custom metadata', () {
    final library = book();
    final result = presenterVisibleLinks(library, {'custom'});
    expect(result.single, same(custom));
  });
}
