import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';

void main() {
  const project = GradeFlowExistingProjectPreview.projectId;
  const channel = 'gradeflow-20260113--classroom-v2-a1b2c3.web.app';

  bool allowed({
    bool enabled = true,
    bool staging = false,
    bool emulators = false,
    bool isWeb = true,
    String projectId = project,
    String host = channel,
  }) =>
      GradeFlowExistingProjectPreview.mayStart(
        enabled: enabled,
        stagingEnabled: staging,
        emulatorEnabled: emulators,
        isWeb: isWeb,
        projectId: projectId,
        originHost: host,
      );

  test('permits precisely the selected Hosting review channel', () {
    expect(allowed(), isTrue);
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(channel),
      isTrue,
    );
  });

  test('login-boxes review is allowed only with explicit matching channel', () {
    const loginHost = 'gradeflow-20260113--login-boxes-7fnnjkwa.web.app';
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(
        loginHost, expectedChannel: 'login-boxes',
      ),
      isTrue,
    );
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(loginHost),
      isFalse,
    );
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(
        channel, expectedChannel: 'login-boxes',
      ),
      isFalse,
    );
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(
        loginHost, expectedChannel: 'arbitrary-preview',
      ),
      isFalse,
    );
    expect(
      allowed(host: 'gradeflow-20260113.web.app'),
      isFalse,
    );
    expect(
      GradeFlowExistingProjectPreview.mayStart(
        enabled: true,
        stagingEnabled: false,
        emulatorEnabled: false,
        isWeb: true,
        projectId: project,
        originHost: loginHost,
        expectedChannel: 'login-boxes',
      ),
      isTrue,
    );
    expect(
      GradeFlowExistingProjectPreview.mayStart(
        enabled: true,
        stagingEnabled: false,
        emulatorEnabled: false,
        isWeb: true,
        projectId: project,
        originHost: 'gradeflow-20260113.web.app',
        expectedChannel: 'login-boxes',
      ),
      isFalse,
    );
  });

  test('classes-v2 preview permits only its exact approved Hosting domain', () {
    const host = 'gradeflow-20260113--classes-v2-w7gbkip2.web.app';
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(
        host, expectedChannel: 'classes-v2',
      ),
      isTrue,
    );
    expect(
      GradeFlowExistingProjectPreview.mayStart(
        enabled: true,
        stagingEnabled: false,
        emulatorEnabled: false,
        isWeb: true,
        projectId: project,
        originHost: host,
        expectedChannel: 'classes-v2',
      ),
      isTrue,
    );
    // The existing default channel and other review channels remain separate.
    expect(GradeFlowExistingProjectPreview.isAllowedPreviewHost(host), isFalse);
    expect(
      GradeFlowExistingProjectPreview.isAllowedPreviewHost(
        host, expectedChannel: 'login-boxes'),
      isFalse,
    );
    for (final invalidHost in [
      'gradeflow-20260113.web.app',
      'gradeflow-20260113.firebaseapp.com',
      'gradeflow-20260113--classes-v2-w7gbkip2.firebaseapp.com',
      'gradeflow-20260113--classes-v2-w7gbkip2.web.app.evil.example',
      'gradeflow-20260113--classes-v3-w7gbkip2.web.app',
      'gradeflow-20260113--live-w7gbkip2.web.app',
    ]) {
      expect(
        GradeFlowExistingProjectPreview.isAllowedPreviewHost(
          invalidHost, expectedChannel: 'classes-v2'),
        isFalse, reason: 'Must fail closed for $invalidHost',
      );
    }
    expect(
      GradeFlowExistingProjectPreview.mayStart(
        enabled: true,
        stagingEnabled: false,
        emulatorEnabled: false,
        isWeb: true,
        projectId: project,
        originHost: host,
        expectedChannel: 'arbitrary-preview',
      ), isFalse,
    );
  });

  test('blocks the live GradeFlow site and other firebaseapp/Hosting sites', () {
    for (final host in <String>[
      'gradeflow-20260113.web.app',
      'gradeflow-20260113.firebaseapp.com',
      'gradeflow-20260113--live-a1b2c3.web.app',
      'gradeflow-20260113--classroom-v3-a1b2c3.web.app',
      'gradeflow-20260113--classroom-v2-a1b2c3.firebaseapp.com',
      'gradeflow-20260113--classroom-v2-a1b2c3.web.app.evil.example',
      'classroom-v2-a1b2c3.web.app',
      'localhost',
      '127.0.0.1',
    ]) {
      expect(allowed(host: host), isFalse, reason: 'blocked host: $host');
    }
  });

  test('blocks wrong project or combinations with staging/emulators/native', () {
    expect(allowed(projectId: 'another-firebase-project'), isFalse);
    expect(allowed(staging: true), isFalse);
    expect(allowed(emulators: true), isFalse);
    expect(allowed(isWeb: false), isFalse);
  });

  test('synthetic demo credentials work only in explicitly enabled previews', () {
    bool isDemo(String email, String password, {bool previewEnabled = true}) =>
        GradeFlowExistingProjectPreview.isSyntheticDemoLogin(
          email: email, password: password, previewEnabled: previewEnabled,
        );
    expect(isDemo('teacher@demo.com', 'demo'), true);
    expect(isDemo(' TEACHER@DEMO.COM ', 'demo'), true);
    expect(isDemo('teacher@demo.com', 'wrong'), false);
    expect(isDemo('a-real-teacher@example.com', 'demo'), false);
    expect(isDemo('teacher@demo.com', 'demo', previewEnabled: false), false);
  });

  test('does not modify ordinary production or dedicated-staging builds', () {
    expect(allowed(enabled: false, host: 'gradeflow-20260113.web.app'), isTrue);
    expect(allowed(enabled: false, host: 'localhost'), isTrue);
  });

  test('permits truncated team-scoped Vercel URLs only in synthetic preview mode',
      () {
    for (final host in const [
      'gradeflow-pr173-full-review.vercel.app',
      'gradeflow-pr173-full-rev-git-91551d-gastonstuart-4233s-projects.vercel.app',
      'gradeflow-pr173-full-rev-git-b7d3f1-gastonstuart-4233s-projects.vercel.app',
    ]) {
      expect(
        GradeFlowExistingProjectPreview.mayStart(
          enabled: true,
          stagingEnabled: false,
          emulatorEnabled: false,
          isWeb: true,
          projectId: project,
          originHost: host,
          expectedChannel: 'classroom-experience-review',
          syntheticPreviewOnly: true,
        ),
        isTrue,
        reason: 'expected Vercel preview host to pass in synthetic mode: $host',
      );
      expect(
        GradeFlowExistingProjectPreview.mayStart(
          enabled: true,
          stagingEnabled: false,
          emulatorEnabled: false,
          isWeb: true,
          projectId: project,
          originHost: host,
          expectedChannel: 'classroom-experience-review',
          syntheticPreviewOnly: false,
        ),
        isFalse,
        reason: 'Vercel host must stay blocked outside synthetic mode: $host',
      );
    }

    for (final blocked in const [
      'gradeflow-pr173-full-rev-evil.vercel.app',
      'gradeflow-pr173-full-review-other.vercel.app',
      'gradeflow-20260113.web.app',
    ]) {
      expect(
        GradeFlowExistingProjectPreview.mayStart(
          enabled: true,
          stagingEnabled: false,
          emulatorEnabled: false,
          isWeb: true,
          projectId: project,
          originHost: blocked,
          expectedChannel: 'classroom-experience-review',
          syntheticPreviewOnly: true,
        ),
        isFalse,
        reason: 'unexpected host must fail closed: $blocked',
      );
    }
  });
}
