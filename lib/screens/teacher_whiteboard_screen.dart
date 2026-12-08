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
  bool _useQuickInk = false;

  void _closeWhiteboard(
    BuildContext context, {
    String? resolvedClassId,
  }) {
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
    final showWallpaper =
        TeacherAppearanceOverlay.showsWorkspaceWallpaper(context);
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
          queryParameters: (resolvedClassId == null || resolvedClassId.isEmpty)
              ? null
              : {'classId': resolvedClassId},
        );
    final embeddedStudio = kIsWeb && !_useQuickInk
        ? buildEmbeddedTeachingStudioFrame(
            key: ValueKey('embedded-studio:${studioUri.toString()}'),
            uri: studioUri,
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
              showStudioToggle: kIsWeb,
              usingQuickInk: _useQuickInk || embeddedStudio == null,
              onBack: () => _closeWhiteboard(
                context,
                resolvedClassId: resolvedClassId,
              ),
              onToggleMode: kIsWeb
                  ? () => setState(() => _useQuickInk = !_useQuickInk)
                  : null,
              onOpenStandalone: kIsWeb && !presenterMode
                  ? () => openTeachingStudio(studioUri)
                  : null,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: embeddedStudio != null
                  ? Material(
                      color: dark ? const Color(0xFF0F172A) : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      elevation: 6,
                      child: embeddedStudio,
                    )
                  : TeacherWhiteboardWorkspace(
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
    required this.showStudioToggle,
    required this.usingQuickInk,
    required this.onBack,
    this.className,
    this.onToggleMode,
    this.onOpenStandalone,
  });

  final bool dark;
  final bool showBack;
  final String? className;
  final bool showStudioToggle;
  final bool usingQuickInk;
  final VoidCallback onBack;
  final VoidCallback? onToggleMode;
  final VoidCallback? onOpenStandalone;

  @override
  Widget build(BuildContext context) {
    final surface = dark
        ? const Color(0xFF111827).withValues(alpha: 0.94)
        : Colors.white.withValues(alpha: 0.96);
    final border = dark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFDCE6ED);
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
          if (showStudioToggle && onToggleMode != null) ...[
            OutlinedButton.icon(
              key: const ValueKey('whiteboard-mode-toggle-btn'),
              onPressed: onToggleMode,
              icon: Icon(
                usingQuickInk
                    ? Icons.picture_as_pdf_outlined
                    : Icons.brush_outlined,
                size: 16,
              ),
              label: Text(usingQuickInk ? 'PDF Studio' : 'Quick ink'),
            ),
            const SizedBox(width: 8),
          ],
          if (onOpenStandalone != null)
            FilledButton.tonalIcon(
              key: const ValueKey('whiteboard-standalone-btn'),
              onPressed: onOpenStandalone,
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Standalone projection'),
            ),
        ],
      ),
    );
  }
}
