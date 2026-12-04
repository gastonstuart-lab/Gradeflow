import 'dart:convert';

import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';

/// Persisted teacher customization for behaviour deduction points and labels.
/// Changes apply only to newly recorded events because each [ParticipationEvent]
/// snapshots its own points and reason at creation time.
class BehaviourPolicyConfig {
  const BehaviourPolicyConfig({
    required this.policy,
    this.customLabels = const <BehaviourReason, String>{},
  });

  factory BehaviourPolicyConfig.defaults() => BehaviourPolicyConfig(
        policy: BehaviourPolicy(),
      );

  final BehaviourPolicy policy;
  final Map<BehaviourReason, String> customLabels;

  String labelFor(BehaviourReason reason) {
    final custom = customLabels[reason]?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return reason.label;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'points': <String, int>{
          for (final reason in BehaviourReason.values)
            reason.name: policy.points[reason] ?? 10,
        },
        'labels': <String, String>{
          for (final entry in customLabels.entries)
            if (entry.value.trim().isNotEmpty &&
                entry.value.trim() != entry.key.label)
              entry.key.name: entry.value.trim(),
        },
      };

  static BehaviourPolicyConfig fromJson(Map<String, dynamic> json) {
    final overrides = <BehaviourReason, int>{};
    final labels = <BehaviourReason, String>{};
    final rawPoints = json['points'];
    if (rawPoints is Map) {
      for (final reason in BehaviourReason.values) {
        final v = rawPoints[reason.name];
        if (v is num) {
          final pts = v.toInt();
          if (pts >= 1 && pts <= 100) overrides[reason] = pts;
        }
      }
    }
    final rawLabels = json['labels'];
    if (rawLabels is Map) {
      for (final reason in BehaviourReason.values) {
        final v = rawLabels[reason.name]?.toString().trim() ?? '';
        if (v.isNotEmpty && v != reason.label) {
          labels[reason] = v;
        }
      }
    }
    return BehaviourPolicyConfig(
      policy: BehaviourPolicy(overrides: overrides),
      customLabels: Map<BehaviourReason, String>.unmodifiable(labels),
    );
  }
}

class BehaviourPolicyPreferences {
  const BehaviourPolicyPreferences({
    required this.ownerId,
    DashboardPreferencesService preferences =
        const DashboardPreferencesService(),
  }) : _preferences = preferences;

  static const String _baseKey = 'behaviour_policy_prefs_v1';

  final String ownerId;
  final DashboardPreferencesService _preferences;

  String get _scopedKey =>
      _preferences.scopedKey(baseKey: _baseKey, userId: ownerId);

  Future<BehaviourPolicyConfig> load() async {
    final raw = await _preferences.readScopedString(scopedKey: _scopedKey);
    if (raw == null || raw.trim().isEmpty) {
      return BehaviourPolicyConfig.defaults();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return BehaviourPolicyConfig.fromJson(decoded);
      }
    } catch (_) {
      // Fall back safely to defaults on malformed local cache.
    }
    return BehaviourPolicyConfig.defaults();
  }

  Future<void> save(BehaviourPolicyConfig config) async {
    await _preferences.writeString(
      key: _scopedKey,
      value: jsonEncode(config.toJson()),
    );
  }

  Future<BehaviourPolicyConfig> reset() async {
    await _preferences.writeString(key: _scopedKey, value: null);
    return BehaviourPolicyConfig.defaults();
  }
}
