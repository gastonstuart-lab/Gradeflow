/// GradeFlow OS — Phase 1 Global Quick Navigator
///
/// Calm, expandable left-edge workspace navigator supporting hover, click/touch,
/// keyboard shortcut (`Alt+N` / `Escape`), pin/unpin on desktop viewports,
/// and per-user favourites & ordering without altering existing Home chrome.
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/workspace_shell.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';

const double kQuickNavigatorWidth = 248.0;
const double kQuickNavigatorPinBreakpoint = 1100.0;

/// Compact far-left edge trigger handle rendered when the rail is unpinned.
class OSQuickNavigatorEdgeHandle extends StatelessWidget {
  const OSQuickNavigatorEdgeHandle({
    super.key,
    required this.onTapOpen,
    required this.onHoverOpen,
  });

  final VoidCallback onTapOpen;
  final VoidCallback onHoverOpen;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHoverOpen(),
      child: Semantics(
        button: true,
        label: 'Open quick navigator',
        child: Tooltip(
          message: 'Open quick navigator (Alt+N)',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('quick-nav-edge-trigger'),
              onTap: onTapOpen,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(14),
              ),
              child: Container(
                width: 22,
                height: 88,
                decoration: BoxDecoration(
                  color: OSColors.surface(dark).withValues(alpha: 0.90),
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(14),
                  ),
                  border: Border(
                    top: BorderSide(color: OSColors.border(dark)),
                    right: BorderSide(color: OSColors.border(dark)),
                    bottom: BorderSide(color: OSColors.border(dark)),
                  ),
                  boxShadow: WorkspaceChrome.panelShadow(
                    context,
                    emphasis: dark ? 1.1 : 0.85,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: OSColors.textSecondary(dark),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Expandable overlay or desktop-pinned workspace rail.
class OSQuickNavigatorRail extends StatefulWidget {
  const OSQuickNavigatorRail({
    super.key,
    required this.teachMode,
    this.presenterMode = false,
    required this.canPin,
    required this.pinned,
    required this.preferences,
    required this.onTogglePin,
    required this.onClose,
    required this.onPreferencesChanged,
    this.onTogglePresenterMode,
    this.onPointerEnter,
    this.onPointerExit,
  });

  final bool teachMode;
  final bool presenterMode;
  final bool canPin;
  final bool pinned;
  final QuickNavigatorPreferences preferences;
  final VoidCallback onTogglePin;
  final VoidCallback onClose;
  final ValueChanged<QuickNavigatorPreferences> onPreferencesChanged;
  final VoidCallback? onTogglePresenterMode;
  final VoidCallback? onPointerEnter;
  final VoidCallback? onPointerExit;

  @override
  State<OSQuickNavigatorRail> createState() => _OSQuickNavigatorRailState();
}

class _OSQuickNavigatorRailState extends State<OSQuickNavigatorRail> {
  bool _editing = false;

  void _toggleEditing() {
    setState(() => _editing = !_editing);
  }

  String _currentPath(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      return router.routeInformationProvider.value.uri.path;
    }
    return '';
  }

  bool _isDestinationActive(
    QuickNavigatorDestination dest,
    GradeFlowOSController controller,
    String path,
  ) {
    if (path.isNotEmpty) {
      switch (dest.id) {
        case QuickNavigatorId.home:
          return path == AppRoutes.home || path == AppRoutes.osHome;
        case QuickNavigatorId.planner:
          return path == AppRoutes.osPlanner;
        case QuickNavigatorId.classes:
          return path == AppRoutes.osClasses || path == AppRoutes.classes;
        case QuickNavigatorId.classroom:
          return path.startsWith(AppRoutes.osClass) &&
              (path.endsWith('/classroom') || path.endsWith('/seating'));
        case QuickNavigatorId.gradebook:
          return path.startsWith(AppRoutes.osClass) &&
              path.endsWith('/gradebook');
        case QuickNavigatorId.whiteboard:
          return path == AppRoutes.whiteboard;
        case QuickNavigatorId.teach:
          return path == AppRoutes.osTeach;
        case QuickNavigatorId.knowledgeHub:
          return path == AppRoutes.osInbox;
        case QuickNavigatorId.communication:
          return path == AppRoutes.communication;
      }
    }
    switch (dest.id) {
      case QuickNavigatorId.home:
        return controller.activeSurface == OSSurface.home;
      case QuickNavigatorId.planner:
        return controller.activeSurface == OSSurface.planner;
      case QuickNavigatorId.classes:
        return controller.activeSurface == OSSurface.classWorkspace &&
            (controller.activeClassId ?? '').isEmpty;
      case QuickNavigatorId.classroom:
      case QuickNavigatorId.gradebook:
        return controller.activeSurface == OSSurface.classWorkspace &&
            (controller.activeClassId ?? '').isNotEmpty;
      case QuickNavigatorId.whiteboard:
        return false;
      case QuickNavigatorId.teach:
        return controller.activeSurface == OSSurface.teach;
      case QuickNavigatorId.communication:
        return controller.activeSurface == OSSurface.communication;
      default:
        return false;
    }
  }

  Future<void> _navigateTo(
    BuildContext context,
    QuickNavigatorDestination dest,
    GradeFlowOSController controller,
  ) async {
    if (widget.presenterMode && !dest.presenterSafe) {
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (dest.requiresClassContext) {
      final classService = Provider.of<ClassService?>(context, listen: false);
      final classes = classService?.activeClasses ?? const <Class>[];
      final preferredId =
          controller.activeClassId ?? controller.lastSelectedClassId;
      Class? targetClass;
      if (preferredId != null &&
          classes.any((c) => c.classId == preferredId)) {
        targetClass = classes.firstWhere((c) => c.classId == preferredId);
      } else if (classes.length == 1) {
        targetClass = classes.first;
      } else if (classes.isNotEmpty) {
        targetClass = await _pickClassDialog(context, dest, classes);
        if (!context.mounted || targetClass == null) return;
      }

      if (!widget.pinned) {
        controller.closeNavigator();
      }
      if (router == null) return;
      if (targetClass == null) {
        router.go(
          widget.presenterMode ? AppRoutes.osHome : AppRoutes.osClasses,
        );
      } else {
        final tool = dest.classTool ?? 'classroom';
        final targetRoute = widget.presenterMode && tool == 'classroom'
            ? Uri(
                path: AppRoutes.osClassroom(targetClass.classId),
                queryParameters: const {'presenter': '1'},
              ).toString()
            : AppRoutes.osClassTool(targetClass.classId, tool);
        router.go(targetRoute);
      }
      return;
    }

    if (!widget.pinned) {
      controller.closeNavigator();
    }
    final route = dest.route;
    if (router != null && route != null) {
      if (dest.id == QuickNavigatorId.whiteboard) {
        // Retain the last selected class when opening from a non-class workspace.
        final activeClassId = (controller.activeClassId ??
                controller.lastSelectedClassId ??
                '')
            .trim();
        final target = Uri(
          path: route,
          queryParameters: {
            if (activeClassId.isNotEmpty) 'classId': activeClassId,
          },
        ).toString();
        router.go(target);
        return;
      }
      router.go(route);
    }
  }

  Future<Class?> _pickClassDialog(
    BuildContext context,
    QuickNavigatorDestination dest,
    List<Class> classes,
  ) {
    return showDialog<Class>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text('Choose a class for ${dest.label}'),
        children: [
          for (final item in classes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, item),
              child: Text('${item.className} · ${item.subject}'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<GradeFlowOSController>();
    final presenterMode = widget.presenterMode;
    final dark = presenterMode || context.isDark;
    final editing = _editing && !presenterMode;
    final cleanPrefs = widget.preferences.sanitized();
    final visible = cleanPrefs.orderedDestinations(
      teachMode: widget.teachMode,
      presenterMode: presenterMode,
    );
    final favList = presenterMode
        ? const <QuickNavigatorDestination>[]
        : visible.where((d) => cleanPrefs.favourites.contains(d.id)).toList();
    final workspaceList = presenterMode
        ? visible
        : visible.where((d) => !cleanPrefs.favourites.contains(d.id)).toList();
    final path = _currentPath(context);
    final appearance = presenterMode || widget.teachMode
        ? null : context.watch<TeacherAppearanceController?>();
    final style = appearance?.navigatorStyle ?? 'original';
    final blur = style == 'original' ? WorkspaceChrome.shellBlur :
        TeacherAppearanceController.isGlassStyle(style)
            ? appearance?.surfaceBlur('navigator', fallback: WorkspaceChrome.shellBlur) ?? WorkspaceChrome.shellBlur
            : 0.0;

    final panel = Material(
      key: const ValueKey('quick-nav-rail'),
      color: Colors.transparent,
      child: ClipRRect(
        borderRadius: widget.pinned
            ? BorderRadius.zero
            : const BorderRadius.horizontal(right: Radius.circular(20)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: blur,
            sigmaY: blur,
          ),
          child: Container(
            width: kQuickNavigatorWidth,
            decoration: BoxDecoration(
              color: TeacherAppearanceController.surfaceFill(appearance, 'navigator',
                presenterMode
                    ? OSColors.teachSurface.withValues(alpha: 0.98)
                    : dark
                        ? OSColors.surface(true).withValues(alpha: 0.94)
                        : Colors.white.withValues(alpha: 0.96),
                style, dark: dark,
              ),
              border: Border(
                right: BorderSide(color: OSColors.border(dark)),
              ),
              boxShadow: widget.pinned
                  ? null
                  : WorkspaceChrome.panelShadow(
                      context,
                      emphasis: dark ? 1.6 : 1.25,
                    ),
            ),
            child: SafeArea(
              right: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RailHeader(
                    dark: dark,
                    presenterMode: presenterMode,
                    canPin: widget.canPin && !presenterMode,
                    pinned: widget.pinned,
                    editing: editing,
                    onTogglePin: () {
                      setState(() => _editing = false);
                      widget.onTogglePin();
                    },
                    onToggleEdit: _toggleEditing,
                    onClose: widget.onClose,
                  ),
                  Divider(height: 1, color: OSColors.border(dark)),
                  if (widget.onTogglePresenterMode != null) ...[
                    _PresenterModeToggleTile(
                      dark: dark,
                      presenterMode: presenterMode,
                      onTap: widget.onTogglePresenterMode!,
                    ),
                    Divider(height: 1, color: OSColors.border(dark)),
                  ],
                  Expanded(
                    child: editing
                        ? ListView(
                            padding: const EdgeInsets.fromLTRB(10, 10, 10, 18),
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                                child: Text(
                                  'Star favourites & adjust order',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: OSColors.textSecondary(dark),
                                  ),
                                ),
                              ),
                              for (int i = 0; i < visible.length; i++)
                                _EditableDestinationTile(
                                  dest: visible[i],
                                  dark: dark,
                                  isFavourite: cleanPrefs.favourites
                                      .contains(visible[i].id),
                                  canMoveUp: i > 0,
                                  canMoveDown: i < visible.length - 1,
                                  onToggleFavourite: () =>
                                      widget.onPreferencesChanged(
                                    cleanPrefs.toggleFavourite(visible[i].id),
                                  ),
                                  onMoveUp: () => widget.onPreferencesChanged(
                                    cleanPrefs.moveItem(visible[i].id, -1),
                                  ),
                                  onMoveDown: () => widget.onPreferencesChanged(
                                    cleanPrefs.moveItem(visible[i].id, 1),
                                  ),
                                ),
                            ],
                          )
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(10, 10, 10, 18),
                            children: [
                              if (favList.isNotEmpty) ...[
                                _SectionLabel(label: 'Favourites', dark: dark),
                                const SizedBox(height: 4),
                                for (final dest in favList)
                                  _DestinationTile(
                                    dest: dest,
                                    dark: dark,
                                    isActive: _isDestinationActive(
                                      dest,
                                      controller,
                                      path,
                                    ),
                                    isFavourite: true,
                                    onTap: () =>
                                        _navigateTo(context, dest, controller),
                                  ),
                                const SizedBox(height: 12),
                              ],
                              _SectionLabel(
                                label: favList.isEmpty
                                    ? 'Workspace'
                                    : 'All destinations',
                                dark: dark,
                              ),
                              const SizedBox(height: 4),
                              for (final dest in workspaceList)
                                _DestinationTile(
                                  dest: dest,
                                  dark: dark,
                                  isActive: _isDestinationActive(
                                    dest,
                                    controller,
                                    path,
                                  ),
                                  isFavourite: false,
                                  onTap: () =>
                                      _navigateTo(context, dest, controller),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.pinned || editing) {
      return panel;
    }

    return MouseRegion(
      onEnter: (_) => widget.onPointerEnter?.call(),
      onExit: (_) => widget.onPointerExit?.call(),
      child: panel,
    );
  }
}

class _RailHeader extends StatelessWidget {
  const _RailHeader({
    required this.dark,
    required this.presenterMode,
    required this.canPin,
    required this.pinned,
    required this.editing,
    required this.onTogglePin,
    required this.onToggleEdit,
    required this.onClose,
  });

  final bool dark;
  final bool presenterMode;
  final bool canPin;
  final bool pinned;
  final bool editing;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleEdit;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  presenterMode ? 'Presenter tools' : 'Quick navigator',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: OSColors.text(dark),
                  ),
                ),
                Text(
                  presenterMode
                      ? 'Classroom-safe view'
                      : (pinned ? 'Pinned workspace rail' : 'Alt+N to toggle'),
                  style: TextStyle(
                    fontSize: 11,
                    color: OSColors.textMuted(dark),
                  ),
                ),
              ],
            ),
          ),
          if (!presenterMode)
            IconButton(
              key: const ValueKey('quick-nav-edit-btn'),
              tooltip: editing ? 'Done editing' : 'Customise favourites & order',
              onPressed: onToggleEdit,
              icon: Icon(
                editing ? Icons.check_rounded : Icons.tune_rounded,
                size: 18,
                color: editing ? OSColors.blue : OSColors.textSecondary(dark),
              ),
              visualDensity: VisualDensity.compact,
            ),
          if (canPin)
            IconButton(
              key: const ValueKey('quick-nav-pin-btn'),
              tooltip: pinned ? 'Unpin navigator' : 'Pin navigator',
              onPressed: onTogglePin,
              icon: Icon(
                pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                size: 18,
                color: pinned ? OSColors.blue : OSColors.textSecondary(dark),
              ),
              visualDensity: VisualDensity.compact,
            ),
          if (!pinned)
            IconButton(
              key: const ValueKey('quick-nav-close-btn'),
              tooltip: 'Collapse navigator',
              onPressed: onClose,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: OSColors.textSecondary(dark),
              ),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}

class _PresenterModeToggleTile extends StatelessWidget {
  const _PresenterModeToggleTile({
    required this.dark,
    required this.presenterMode,
    required this.onTap,
  });

  final bool dark;
  final bool presenterMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = presenterMode ? OSColors.teachAccent : OSColors.blue;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('quick-nav-presenter-toggle'),
          onTap: onTap,
          borderRadius: OSRadius.smBr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: presenterMode ? 0.16 : 0.08),
              borderRadius: OSRadius.smBr,
              border: Border.all(
                color: accent.withValues(alpha: presenterMode ? 0.45 : 0.22),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  presenterMode
                      ? Icons.co_present_rounded
                      : Icons.cast_for_education_rounded,
                  size: 18,
                  color: accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        presenterMode
                            ? 'Exit presenter mode'
                            : 'Presenter mode',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: OSColors.text(dark),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        presenterMode
                            ? 'Restore teacher workspace'
                            : 'Hide grades, messages & tasks',
                        style: TextStyle(
                          fontSize: 11,
                          color: OSColors.textMuted(dark),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  presenterMode
                      ? Icons.close_fullscreen_rounded
                      : Icons.visibility_off_outlined,
                  size: 16,
                  color: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.dark});

  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: OSColors.textMuted(dark),
        ),
      ),
    );
  }
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.dest,
    required this.dark,
    required this.isActive,
    required this.isFavourite,
    required this.onTap,
  });

  final QuickNavigatorDestination dest;
  final bool dark;
  final bool isActive;
  final bool isFavourite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = OSColors.blue;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('quick-nav-item-${dest.id}'),
          onTap: onTap,
          borderRadius: OSRadius.smBr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: isActive
                  ? activeColor.withValues(alpha: dark ? 0.20 : 0.11)
                  : Colors.transparent,
              borderRadius: OSRadius.smBr,
              border: Border.all(
                color: isActive
                    ? activeColor.withValues(alpha: dark ? 0.40 : 0.25)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  dest.icon,
                  size: 19,
                  color: isActive
                      ? activeColor
                      : OSColors.textSecondary(dark),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dest.label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight:
                              isActive ? FontWeight.w700 : FontWeight.w600,
                          color: isActive ? activeColor : OSColors.text(dark),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        dest.subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: OSColors.textMuted(dark),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isFavourite)
                  Icon(
                    Icons.star_rounded,
                    size: 14,
                    color: OSColors.amber,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditableDestinationTile extends StatelessWidget {
  const _EditableDestinationTile({
    required this.dest,
    required this.dark,
    required this.isFavourite,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggleFavourite,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final QuickNavigatorDestination dest;
  final bool dark;
  final bool isFavourite;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onToggleFavourite;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      decoration: BoxDecoration(
        color: OSColors.panelSurface(dark),
        borderRadius: OSRadius.smBr,
        border: Border.all(color: OSColors.border(dark)),
      ),
      child: Row(
        children: [
          Icon(dest.icon, size: 17, color: OSColors.textSecondary(dark)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              dest.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: OSColors.text(dark),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            key: ValueKey('quick-nav-fav-${dest.id}'),
            tooltip: isFavourite ? 'Remove favourite' : 'Add favourite',
            onPressed: onToggleFavourite,
            icon: Icon(
              isFavourite ? Icons.star_rounded : Icons.star_border_rounded,
              size: 18,
              color: isFavourite
                  ? OSColors.amber
                  : OSColors.textSecondary(dark),
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
          IconButton(
            key: ValueKey('quick-nav-up-${dest.id}'),
            tooltip: 'Move up',
            onPressed: canMoveUp ? onMoveUp : null,
            icon: const Icon(Icons.arrow_upward_rounded, size: 16),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 28),
          ),
          IconButton(
            key: ValueKey('quick-nav-down-${dest.id}'),
            tooltip: 'Move down',
            onPressed: canMoveDown ? onMoveDown : null,
            icon: const Icon(Icons.arrow_downward_rounded, size: 16),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 28),
          ),
        ],
      ),
    );
  }
}
