import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/platform/teaching_studio_navigation.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/components/animated_page_background.dart';
import 'package:gradeflow/components/teacher_whiteboard.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';
import 'package:provider/provider.dart';

class TeacherWhiteboardScreen extends StatefulWidget {
  final TeacherWhiteboardController? controller;
  final bool showCloseButton;
  final String? classId;
  final String? returnRoute;

  const TeacherWhiteboardScreen({
    super.key,
    this.controller,
    this.showCloseButton = true,
    this.classId,
    this.returnRoute,
  });

  @override
  State<TeacherWhiteboardScreen> createState() =>
      _TeacherWhiteboardScreenState();
}

class _TeacherWhiteboardScreenState extends State<TeacherWhiteboardScreen> {
  void _closeWhiteboard(BuildContext context, {String? resolvedClassId}) {
    final targetReturn = widget.returnRoute?.trim();
    if (targetReturn != null && targetReturn.isNotEmpty) {
      context.go(targetReturn);
      return;
    }
    if (Navigator.of(context).canPop()) {
      context.pop();
      return;
    }

    if (resolvedClassId != null && resolvedClassId.trim().isNotEmpty) {
      context.go(AppRoutes.osClassWorkspace(resolvedClassId.trim()));
      return;
    }

    final os = Provider.of<GradeFlowOSController?>(context, listen: false);
    switch (os?.activeSurface ?? OSSurface.home) {
      case OSSurface.classWorkspace:
        final classId = os?.activeClassId;
        if (classId != null && classId.trim().isNotEmpty) {
          context.go('${AppRoutes.osClass}/$classId');
          return;
        }
        context.go(AppRoutes.osHome);
        return;
      case OSSurface.teach:
        context.go(AppRoutes.osTeach);
        return;
      case OSSurface.planner:
        context.go(AppRoutes.osPlanner);
        return;
      case OSSurface.communication:
        context.go(AppRoutes.communication);
        return;
      case OSSurface.home:
      case OSSurface.other:
        context.go(AppRoutes.osHome);
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final os = Provider.of<GradeFlowOSController?>(context);
    final classes = Provider.of<ClassService?>(context);
    final presenterMode = os?.presenterMode ?? false;
    final showWallpaper = TeacherAppearanceOverlay.showsWorkspaceWallpaper(
      context,
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rawClassId = widget.classId?.trim();
    final resolvedClassId = (rawClassId != null && rawClassId.isNotEmpty)
        ? rawClassId
        : os?.activeClassId?.trim();
    Class? activeClass;
    if (resolvedClassId != null &&
        resolvedClassId.isNotEmpty &&
        classes != null) {
      for (final item in classes.activeClasses) {
        if (item.classId == resolvedClassId) {
          activeClass = item;
          break;
        }
      }
    }

    final studioUri = Uri.base.resolve('/teaching-studio/').replace(
      queryParameters: {
        'workspace': '1',
        if (resolvedClassId != null && resolvedClassId.isNotEmpty)
          'classId': resolvedClassId,
      },
    );
    final covered = presenterMode ||
        (os?.navigatorOpen == true && os?.navigatorPinned != true) ||
        os?.launcherOpen == true ||
        os?.shadeOpen == true ||
        os?.assistantOpen == true ||
        os?.idleActive == true ||
        !(ModalRoute.isCurrentOf(context) ?? true);
    final embeddedStudio = kIsWeb
        ? buildEmbeddedTeachingStudioFrame(
            key: ValueKey('embedded-studio:${studioUri.toString()}'),
            uri: studioUri,
            visible: !covered,
            dark: dark,
          )
        : null;

    final bodyContent = SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            _WhiteboardWorkspaceHeader(
              dark: dark,
              showBack: widget.showCloseButton && !presenterMode,
              className: presenterMode ? null : activeClass?.className,
              onBack: () =>
                  _closeWhiteboard(context, resolvedClassId: resolvedClassId),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: embeddedStudio ??
                  TeacherWhiteboardWorkspace(
                    controller: widget.controller,
                    title: 'Teacher whiteboard',
                    showStatusChips: false,
                    fillAvailableHeight: true,
                    onClose: widget.showCloseButton && !presenterMode
                        ? () => _closeWhiteboard(
                              context,
                              resolvedClassId: resolvedClassId,
                            )
                        : null,
                  ),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: showWallpaper
          ? bodyContent
          : AnimatedPageBackground(child: bodyContent),
    );
  }
}

class _WhiteboardWorkspaceHeader extends StatelessWidget {
  const _WhiteboardWorkspaceHeader({
    required this.dark,
    required this.showBack,
    required this.onBack,
    this.className,
  });

  final bool dark;
  final bool showBack;
  final String? className;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final surface = dark
        ? const Color(0xFF111827).withValues(alpha: 0.94)
        : Colors.white.withValues(alpha: 0.96);
    final border =
        dark ? Colors.white.withValues(alpha: 0.12) : const Color(0xFFDCE6ED);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          if (showBack) ...[
            TextButton.icon(
              key: const ValueKey('whiteboard-back-btn'),
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: Text(className == null ? 'Back' : 'Back to $className'),
            ),
            const SizedBox(width: 6),
          ],
          const Icon(Icons.draw_rounded, size: 18, color: Color(0xFF187F79)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              className == null
                  ? 'Whiteboard & PDF Studio'
                  : 'Whiteboard & PDF Studio · $className',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: OSColors.text(dark),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
