import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

/// Communication Centre Slice D — Restricted Attendance Office View.
///
/// - Reachable ONLY for provisioned Attendance Office / Admin roles.
/// - Completely hidden in Teach Mode (zero student names, IDs, statuses, or
///   semantic labels exposed).
/// - "Mark as handled" records a strictly neutral factual status and never
///   asserts parent contact or external log updates.
class AttendanceOfficeWorkspace extends StatelessWidget {
  const AttendanceOfficeWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return const Center(
        key: ValueKey('office-teach-mode-redacted'),
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Attendance follow-up records are hidden in Teach Mode.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final service = context.watch<AttendanceFollowUpService>();
    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!service.canAccessOfficeView) {
      return const Center(
        key: ValueKey('office-access-denied'),
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Office View is restricted to authorized Attendance Office and Admin staff.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final followUps = service.records
        .where((r) => r.status != LessonAttendanceStatus.present)
        .toList();
    if (followUps.isEmpty) {
      return const Center(
        child: Text('No late or absent lesson records require review.'),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: followUps.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final rec = followUps[index];
        final isHandled = rec.followUpStatus == OfficeFollowUpStatus.handled;
        return ListTile(
          key: ValueKey('office-record-${rec.recordKey}'),
          leading: Icon(
            rec.status == LessonAttendanceStatus.absent
                ? Icons.person_off_outlined
                : Icons.schedule_outlined,
          ),
          title: Text('${rec.studentDisplayName} · ${rec.className}'),
          subtitle: Text(
            '${rec.status.name.toUpperCase()} (${rec.dateIso} ${rec.period}) · ${rec.neutralStatusSummary}',
          ),
          trailing: isHandled
              ? const Chip(label: Text('Handled'))
              : FilledButton.tonal(
                  key: ValueKey('office-handle-btn-${rec.recordKey}'),
                  onPressed: () => service.markHandled(rec.recordKey),
                  child: const Text('Mark as handled'),
                ),
        );
      },
    );
  }
}
