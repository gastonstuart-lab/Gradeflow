/// Compact, searchable workspace launcher opened from the floating dock.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/services/class_service.dart';

class OSLauncher extends StatefulWidget {
  const OSLauncher({
    super.key,
    required this.onClose,
    required this.preferences,
    required this.onPreferencesChanged,
  });

  final VoidCallback onClose;
  final QuickNavigatorPreferences preferences;
  final ValueChanged<QuickNavigatorPreferences> onPreferencesChanged;

  @override
  State<OSLauncher> createState() => _OSLauncherState();
}

class _OSLauncherState extends State<OSLauncher> {
  String _query = '';

  Future<void> _open(QuickNavigatorDestination destination) async {
    final router = GoRouter.maybeOf(context);
    final controller = context.read<GradeFlowOSController>();
    if (controller.presenterMode || router == null) return;
    var route = destination.route;
    if (destination.requiresClassContext) {
      final classes =
          context.read<ClassService?>()?.activeClasses ?? const <Class>[];
      final preferredId =
          controller.activeClassId ?? controller.lastSelectedClassId;
      Class? target;
      for (final item in classes) {
        if (item.classId == preferredId) {
          target = item;
          break;
        }
      }
      if (target == null && classes.length == 1) target = classes.first;
      if (target == null && classes.isNotEmpty) {
        target = await showDialog<Class>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: Text('Choose a class for ${destination.label}'),
            children: [
              for (final item in classes)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialogContext, item),
                  child: Text(item.className),
                ),
            ],
          ),
        );
        if (!mounted || target == null || controller.presenterMode) return;
      }
      route = target == null
          ? AppRoutes.osClasses
          : AppRoutes.osClassTool(target.classId, destination.classTool!);
    }
    if (route == null) return;
    widget.onClose();
    router.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<GradeFlowOSController>();
    if (controller.presenterMode) return const SizedBox.shrink();
    final dark = context.isDark;
    final preferences = widget.preferences;
    final all = preferences.orderedDestinations(teachMode: false);
    final entries = <_LauncherEntry>[
      for (final dest in all)
        _LauncherEntry(dest, _groupFor(dest.id), () => _open(dest),
            canPin: true),
      _LauncherEntry(
        const QuickNavigatorDestination(
          id: 'activities',
          label: 'Activities',
          subtitle: 'Name wheel, teams & races',
          icon: Icons.celebration_rounded,
          route: '${AppRoutes.osTeach}?tool=activities',
        ),
        'Teach',
        () {
          final router = GoRouter.maybeOf(context);
          if (router == null) return;
          final activeId = controller.activeClassId ??
              Provider.of<ClassService?>(context, listen: false)
                  ?.activeClasses
                  .firstOrNull
                  ?.classId;
          widget.onClose();
          if (activeId != null && activeId.trim().isNotEmpty) {
            controller.setSurface(OSSurface.teach, classId: activeId);
          }
          router.go('${AppRoutes.osTeach}?tool=activities');
        },
      ),
      _LauncherEntry(
        const QuickNavigatorDestination(
          id: 'assistant',
          label: 'Assistant',
          subtitle: 'Ask InstructOS',
          icon: Icons.auto_awesome_rounded,
        ),
        'School & setup',
        () {
          widget.onClose();
          controller.openAssistant();
        },
      ),
      _LauncherEntry(_connected, 'School & setup', () => _open(_connected)),
      _LauncherEntry(
        _classicHome,
        'School & setup',
        () => _open(_classicHome),
      ),
    ];
    final matching = entries.where((entry) => entry.matches(_query)).toList();
    final favourites = matching
        .where((entry) => preferences.favourites.contains(entry.destination.id))
        .toList();
    final remaining = matching.where((entry) => !favourites.contains(entry));
    final groups = <String, List<_LauncherEntry>>{
      if (favourites.isNotEmpty) 'Favourites': favourites,
      for (final group in ['Teach', 'Plan', 'School & setup'])
        group: remaining.where((entry) => entry.group == group).toList(),
    };

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, available) {
          final wide = available.maxWidth >= 680;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  12, 12, 12, available.maxHeight >= 460 ? 76 : 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 680,
                  maxHeight: wide ? 510 : 540,
                ),
                child: Material(
                  color: OSColors.surface(dark),
                  shape: RoundedRectangleBorder(
                    borderRadius: OSRadius.xlBr,
                    side: BorderSide(color: OSColors.border(dark)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 8, 0),
                        child: Row(
                          children: [
                            const Icon(Icons.apps_rounded, size: 22),
                            const SizedBox(width: 10),
                            Text('All Apps',
                                style: Theme.of(context).textTheme.titleMedium),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Close All Apps',
                              onPressed: widget.onClose,
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: TextField(
                          key: const ValueKey('all-apps-search'),
                          textInputAction: TextInputAction.search,
                          onChanged: (value) => setState(
                              () => _query = value.trim().toLowerCase()),
                          onSubmitted: (value) {
                            final results = entries.where(
                              (entry) =>
                                  entry.matches(value.trim().toLowerCase()),
                            );
                            if (results.length == 1) results.single.onTap();
                          },
                          decoration: const InputDecoration(
                            hintText: 'Search apps',
                            prefixIcon: Icon(Icons.search_rounded),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          children: [
                            if (matching.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('No matching apps'),
                              ),
                            for (final group in groups.entries)
                              if (group.value.isNotEmpty) ...[
                                Padding(
                                  padding:
                                      const EdgeInsets.only(top: 8, bottom: 3),
                                  child: Text(group.key,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium),
                                ),
                                LayoutBuilder(
                                  builder: (context, bounds) {
                                    final twoColumns = bounds.maxWidth >= 530;
                                    final tileWidth = twoColumns
                                        ? (bounds.maxWidth - 8) / 2
                                        : bounds.maxWidth;
                                    return Wrap(
                                      spacing: 8,
                                      runSpacing: 2,
                                      children: [
                                        for (final entry in group.value)
                                          SizedBox(
                                            width: tileWidth,
                                            child: _tile(context, entry),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, _LauncherEntry entry) {
    final dest = entry.destination;
    final prefs = widget.preferences;
    final pinned = prefs.favourites.contains(dest.id);
    return ListTile(
      key: ValueKey('all-apps-${dest.id}'),
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: OSRadius.lgBr),
      tileColor: OSColors.blue.withValues(alpha: 0.05),
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.only(left: 10, right: 4),
      leading: Icon(dest.icon, color: OSColors.blue),
      title: Text(dest.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle:
          Text(dest.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: entry.onTap,
      trailing: entry.canPin
          ? IconButton(
              tooltip: pinned
                  ? 'Remove ${dest.label} from favourites'
                  : 'Add ${dest.label} to favourites',
              onPressed: () =>
                  widget.onPreferencesChanged(prefs.toggleFavourite(dest.id)),
              icon: Icon(
                  pinned ? Icons.star_rounded : Icons.star_border_rounded,
                  color: pinned ? OSColors.amber : null,
                  size: 20),
            )
          : null,
    );
  }
}

const _connected = QuickNavigatorDestination(
  id: 'connected',
  label: 'Connected',
  subtitle: 'School connections & admin',
  icon: Icons.admin_panel_settings_rounded,
  route: AppRoutes.admin,
);

const _classicHome = QuickNavigatorDestination(
  id: 'classicHome',
  label: 'Classic Home tools',
  subtitle: 'Older dashboard and shortcuts',
  icon: Icons.history_rounded,
  route: '${AppRoutes.osHome}?tools=classic',
);

String _groupFor(String id) {
  switch (id) {
    case QuickNavigatorId.classroom:
    case QuickNavigatorId.gradebook:
    case QuickNavigatorId.whiteboard:
    case QuickNavigatorId.classes:
      return 'Teach';
    case QuickNavigatorId.home:
    case QuickNavigatorId.planner:
      return 'Plan';
    default:
      return 'School & setup';
  }
}

class _LauncherEntry {
  const _LauncherEntry(this.destination, this.group, this.onTap,
      {this.canPin = false});

  final QuickNavigatorDestination destination;
  final String group;
  final VoidCallback onTap;
  final bool canPin;

  bool matches(String query) {
    final index =
        '${destination.label} ${destination.subtitle} $group'.toLowerCase();
    return query.split(RegExp(r'\s+')).every(index.contains);
  }
}
