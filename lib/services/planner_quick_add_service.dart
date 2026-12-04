import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:provider/provider.dart';

/// Persists Communication-sourced tasks/events directly into the teacher's
/// scoped Planner reminders store (`dashboard_reminders_v1:<uid>`).
class PlannerQuickAddService {
  const PlannerQuickAddService({
    DashboardPreferencesService preferences =
        const DashboardPreferencesService(),
  }) : _preferences = preferences;

  static const String _remindersBaseKey = 'dashboard_reminders_v1';
  static const String _legacyRemindersKey = 'dashboard_reminders';
  static const String _migrationFlagKey = 'dashboard_reminders_migrated_v1';

  final DashboardPreferencesService _preferences;

  Future<void> addReminder({
    required String userId,
    required String text,
    required DateTime date,
    String kind = 'task',
    List<String> classIds = const <String>[],
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Reminder text cannot be empty');
    }
    final scopedKey = _preferences.scopedKey(
      baseKey: _remindersBaseKey,
      userId: userId,
    );
    final existing = await _preferences.readScopedJsonList(
      scopedKey: scopedKey,
      legacyKey: _legacyRemindersKey,
      migrationFlagKey: _migrationFlagKey,
    );
    final day = DateTime(date.year, date.month, date.day);
    final nextItems = <Object?>[
      for (final raw in existing)
        if (raw is Map) Map<String, dynamic>.from(raw),
      <String, dynamic>{
        'text': trimmed,
        'timestamp': day.toIso8601String(),
        'endDate': null,
        'kind': kind,
        'done': false,
        'classIds': classIds.isEmpty ? null : classIds,
      },
    ];
    await _preferences.writeJsonList(key: scopedKey, items: nextItems);
  }
}

/// Review modal prompting the teacher to confirm title and date before saving
/// a Communication item into their scoped Planner.
Future<void> showAddToPlannerDialog(
  BuildContext context, {
  required String suggestedTitle,
  required String sourceLabel,
  String? userId,
  List<String> classIds = const <String>[],
  PlannerQuickAddService service = const PlannerQuickAddService(),
}) async {
  final effectiveUid = userId ??
      Provider.of<AuthService?>(context, listen: false)?.currentUser?.userId;
  if (effectiveUid == null || effectiveUid.trim().isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Sign in required to save Planner tasks.')),
    );
    return;
  }

  final cleanTitle = suggestedTitle.trim();
  final cleanSource = sourceLabel.trim();
  final initialText = cleanSource.isEmpty
      ? cleanTitle
      : '$cleanTitle · [$cleanSource]';
  final textCtrl = TextEditingController(text: initialText);
  var selectedDate = DateUtils.dateOnly(DateTime.now().add(const Duration(days: 1)));

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text('Add to Planner'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Source: $cleanSource',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('comm-planner-title-field'),
                    controller: textCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Planner task or reminder',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Date: ${MaterialLocalizations.of(context).formatShortDate(selectedDate)}',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: selectedDate,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2032),
                          );
                          if (picked != null) {
                            setState(() => selectedDate = picked);
                          }
                        },
                        icon: const Icon(Icons.calendar_today_outlined, size: 16),
                        label: const Text('Choose date'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('comm-planner-save-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Save to Planner'),
              ),
            ],
          );
        },
      );
    },
  );

  final finalText = textCtrl.text.trim();
  textCtrl.dispose();
  if (confirmed != true || finalText.isEmpty || !context.mounted) return;

  await service.addReminder(
    userId: effectiveUid,
    text: finalText,
    date: selectedDate,
    classIds: classIds,
  );
  if (!context.mounted) return;

  final os = Provider.of<GradeFlowOSController?>(context, listen: false);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('Saved to Planner: $finalText'),
      action: os == null
          ? null
          : SnackBarAction(
              label: 'Open Planner',
              onPressed: () => os.setSurface(OSSurface.planner),
            ),
    ),
  );
}
