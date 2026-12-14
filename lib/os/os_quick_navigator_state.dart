/// Phase 1 Global Quick Navigator state, canonical destination registry,
/// and per-account persisted preferences.
library;

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:gradeflow/config/equipment_live_safety.dart';
import 'package:gradeflow/config/equipment_staging_safety.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';

class QuickNavigatorDestination {
  const QuickNavigatorDestination({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    this.route,
    this.requiresClassContext = false,
    this.classTool,
    this.hideInTeachMode = false,
    this.presenterSafe = false,
  });

  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final String? route;
  final bool requiresClassContext;
  final String? classTool;
  final bool hideInTeachMode;
  final bool presenterSafe;
}

class QuickNavigatorId {
  QuickNavigatorId._();

  static const String home = 'home';
  static const String planner = 'planner';
  static const String classes = 'classes';
  static const String classroom = 'classroom';
  static const String gradebook = 'gradebook';
  static const String whiteboard = 'whiteboard';
  static const String knowledgeHub = 'knowledgeHub';
  static const String equipment = 'equipment';
  static const String communication = 'communication';
  static const String teach = 'teach';
}

/// Curated canonical destinations exposed in the expandable rail.
/// Excludes unimplemented OS stubs (Files/Reports/Settings), legacy `/class/*`
/// compatibility routes, and unreviewed `/admin` surfaces.
class QuickNavigatorRegistry {
  QuickNavigatorRegistry._();

  static List<QuickNavigatorDestination> get all => [
    QuickNavigatorDestination(
      id: QuickNavigatorId.home,
      label: 'Home',
      subtitle: 'Teaching dashboard',
      icon: Icons.home_rounded,
      route: AppRoutes.osHome,
      presenterSafe: true,
    ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.planner,
      label: 'Planner',
      subtitle: 'Timetable, tasks & cover',
      icon: Icons.calendar_month_rounded,
      route: AppRoutes.osPlanner,
    ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.classes,
      label: 'Classes',
      subtitle: 'All class groups',
      icon: Icons.class_rounded,
      route: AppRoutes.osClasses,
    ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.classroom,
      label: 'Classroom',
      subtitle: 'Seating map & lesson tools',
      icon: Icons.event_seat_rounded,
      requiresClassContext: true,
      classTool: 'classroom',
      presenterSafe: true,
    ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.gradebook,
      label: 'Gradebook',
      subtitle: 'Scores, periods & Excel',
      icon: Icons.menu_book_rounded,
      requiresClassContext: true,
      classTool: 'gradebook',
    ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.whiteboard,
      label: 'Whiteboard & PDF',
      subtitle: 'Teaching Studio & ink',
      icon: Icons.draw_rounded,
      route: AppRoutes.whiteboard,
      presenterSafe: true,
    ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.knowledgeHub,
      label: 'Knowledge Hub',
      subtitle: 'Imports, Drive & school docs',
      icon: Icons.move_to_inbox_rounded,
      route: AppRoutes.osInbox,
    ),
    if (GradeFlowExistingProjectPreview.enabled ||
        EquipmentStagingSafety.routeAvailable ||
        EquipmentLiveSafety.routeAvailable)
      QuickNavigatorDestination(
        id: QuickNavigatorId.equipment,
        label: 'Equipment',
        subtitle: 'iPads, laptops & QR custody',
        icon: Icons.devices_other_rounded,
        route: AppRoutes.osEquipment,
        hideInTeachMode: true,
        presenterSafe: false,
      ),
    QuickNavigatorDestination(
      id: QuickNavigatorId.communication,
      label: 'Communication',
      subtitle: 'Notices & staff threads',
      icon: Icons.forum_rounded,
      route: AppRoutes.communication,
      hideInTeachMode: true,
    ),
  ];

  static QuickNavigatorDestination? byId(String id) {
    for (final dest in all) {
      if (dest.id == id) return dest;
    }
    return null;
  }

  static List<String> get defaultOrder =>
      List<String>.unmodifiable(all.map((d) => d.id));
}

@immutable
class QuickNavigatorPreferences {
  const QuickNavigatorPreferences({
    required this.order,
    required this.favourites,
    required this.pinned,
  });

  factory QuickNavigatorPreferences.defaults() => QuickNavigatorPreferences(
        order: QuickNavigatorRegistry.defaultOrder,
        favourites: const <String>{},
        pinned: false,
      );

  final List<String> order;
  final Set<String> favourites;
  final bool pinned;

  QuickNavigatorPreferences sanitized() {
    final seen = <String>{};
    final cleanOrder = <String>[];
    for (final id in order) {
      if (QuickNavigatorRegistry.byId(id) != null && seen.add(id)) {
        cleanOrder.add(id);
      }
    }
    for (final dest in QuickNavigatorRegistry.all) {
      if (seen.add(dest.id)) {
        cleanOrder.add(dest.id);
      }
    }
    final cleanFavs = favourites
        .where((id) => QuickNavigatorRegistry.byId(id) != null)
        .toSet();
    return QuickNavigatorPreferences(
      order: List<String>.unmodifiable(cleanOrder),
      favourites: Set<String>.unmodifiable(cleanFavs),
      pinned: pinned,
    );
  }

  List<QuickNavigatorDestination> orderedDestinations({
    required bool teachMode,
    bool presenterMode = false,
  }) {
    final clean = sanitized();
    final result = <QuickNavigatorDestination>[];
    for (final id in clean.order) {
      final dest = QuickNavigatorRegistry.byId(id);
      if (dest == null) continue;
      if (presenterMode && !dest.presenterSafe) continue;
      if (teachMode && dest.hideInTeachMode) continue;
      result.add(dest);
    }
    return result;
  }

  QuickNavigatorPreferences toggleFavourite(String id) {
    if (QuickNavigatorRegistry.byId(id) == null) return this;
    final clean = sanitized();
    final nextFavs = Set<String>.from(clean.favourites);
    if (!nextFavs.add(id)) {
      nextFavs.remove(id);
    }
    return QuickNavigatorPreferences(
      order: clean.order,
      favourites: nextFavs,
      pinned: clean.pinned,
    ).sanitized();
  }

  QuickNavigatorPreferences moveItem(String id, int delta) {
    final clean = sanitized();
    final idx = clean.order.indexOf(id);
    if (idx < 0 || delta == 0) return clean;
    final target = (idx + delta).clamp(0, clean.order.length - 1).toInt();
    if (target == idx) return clean;
    final nextOrder = List<String>.from(clean.order);
    final moved = nextOrder.removeAt(idx);
    nextOrder.insert(target, moved);
    return QuickNavigatorPreferences(
      order: nextOrder,
      favourites: clean.favourites,
      pinned: clean.pinned,
    ).sanitized();
  }

  QuickNavigatorPreferences setPinned(bool value) {
    final clean = sanitized();
    return QuickNavigatorPreferences(
      order: clean.order,
      favourites: clean.favourites,
      pinned: value,
    );
  }

  Map<String, dynamic> toJson() {
    final clean = sanitized();
    return <String, dynamic>{
      'order': clean.order,
      'favourites': clean.favourites.toList()..sort(),
      'pinned': clean.pinned,
    };
  }

  factory QuickNavigatorPreferences.fromJson(Map<String, dynamic> json) {
    final rawOrder = (json['order'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>()
        .toList();
    final rawFavs = (json['favourites'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>()
        .toSet();
    final pinned = json['pinned'] == true;
    return QuickNavigatorPreferences(
      order: rawOrder,
      favourites: rawFavs,
      pinned: pinned,
    ).sanitized();
  }
}

class QuickNavigatorPreferencesStore {
  const QuickNavigatorPreferencesStore({
    this.preferences = const DashboardPreferencesService(),
  });

  static const String _baseKey = 'quick_navigator_prefs:v1';

  final DashboardPreferencesService preferences;

  Future<QuickNavigatorPreferences> loadForUser(String? userId) async {
    final cleanUid = (userId ?? '').trim();
    if (cleanUid.isEmpty) {
      return QuickNavigatorPreferences.defaults();
    }
    try {
      final raw = await preferences.readScopedString(
        scopedKey: preferences.scopedKey(baseKey: _baseKey, userId: cleanUid),
      );
      if (raw == null || raw.trim().isEmpty) {
        return QuickNavigatorPreferences.defaults();
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return QuickNavigatorPreferences.fromJson(decoded);
      }
      if (decoded is Map) {
        return QuickNavigatorPreferences.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {
      // Fall back safely to defaults on malformed storage.
    }
    return QuickNavigatorPreferences.defaults();
  }

  Future<void> saveForUser(
    String? userId,
    QuickNavigatorPreferences value,
  ) async {
    final cleanUid = (userId ?? '').trim();
    if (cleanUid.isEmpty) return;
    await preferences.writeString(
      key: preferences.scopedKey(baseKey: _baseKey, userId: cleanUid),
      value: jsonEncode(value.sanitized().toJson()),
    );
  }
}
