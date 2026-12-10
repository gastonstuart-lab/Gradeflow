export 'teaching_studio_navigation_stub.dart'
    if (dart.library.js_interop) 'teaching_studio_navigation_web.dart';

// Keep the release URL stable within a running app, but invalidate cached
// entry documents on the next release. Class and draft identities are unchanged.
const teachingStudioRelease = String.fromEnvironment(
  'GRADEFLOW_STUDIO_RELEASE',
  defaultValue: 'compact-toolbar-v2',
);

Uri embeddedTeachingStudioUri(Uri base, {String? classId}) {
  final normalizedClassId = classId?.trim();
  return base.resolve('/teaching-studio/').replace(
    queryParameters: {
      'workspace': '1',
      'release': teachingStudioRelease,
      if (normalizedClassId != null && normalizedClassId.isNotEmpty)
        'classId': normalizedClassId,
    },
  );
}
