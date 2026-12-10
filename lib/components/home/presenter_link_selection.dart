import 'package:gradeflow/models/personal_link_library.dart';

/// The shared Home library remains unchanged by projector selections.
const presenterDefaultLinkIds = <String>{
  'tool:studio', 'tool:classroom', 'tool:science',
};

const _eligibleBuiltIns = <String>{
  ...presenterDefaultLinkIds, 'tool:ied',
};

List<PersonalLink> presenterEligibleLinks(PersonalLinkLibrary book) =>
    book.links.where((link) =>
        !link.builtIn || _eligibleBuiltIns.contains(link.id)).toList();

/// Use known safe built-in metadata until the teacher explicitly opts in.
List<PersonalLink> presenterVisibleLinks(
    PersonalLinkLibrary book, Set<String>? selectedIds) {
  if (selectedIds == null) {
    return PersonalLinkLibrary.initial().links
        .where((link) => presenterDefaultLinkIds.contains(link.id)).toList();
  }
  return presenterEligibleLinks(book)
      .where((link) => selectedIds.contains(link.id)).toList();
}
