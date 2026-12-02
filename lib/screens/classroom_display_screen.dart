import 'package:flutter/material.dart';
import 'package:gradeflow/components/classroom_display_stage.dart';
import 'package:gradeflow/services/classroom_display_controller.dart';
import 'package:gradeflow/services/classroom_display_transport.dart';

/// Standalone student-safe Classroom Display root app.
///
/// Mounted directly from `main()` BEFORE `FirebaseService.maybeInitialize()`,
/// BEFORE `AppProviders`, and OUTSIDE `AppRouter` / `GradeFlowOSShell`.
/// Zero private teacher services exist in this widget tree.
class DisplayOnlyApp extends StatefulWidget {
  const DisplayOnlyApp({
    super.key,
    required this.sessionId,
    this.transport,
    this.heartbeatTimeout = const Duration(seconds: 6),
  });

  final String sessionId;
  final ClassroomDisplayTransport? transport;
  final Duration heartbeatTimeout;

  @override
  State<DisplayOnlyApp> createState() => _DisplayOnlyAppState();
}

class _DisplayOnlyAppState extends State<DisplayOnlyApp> {
  late final ClassroomDisplayReceiverController _receiver;

  @override
  void initState() {
    super.initState();
    _receiver = ClassroomDisplayReceiverController(
      sessionId: widget.sessionId,
      transport: widget.transport,
      heartbeatTimeout: widget.heartbeatTimeout,
    );
  }

  @override
  void dispose() {
    _receiver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Classroom Display',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: AnimatedBuilder(
          animation: _receiver,
          builder: (context, _) {
            return ClassroomDisplayStage(
              snapshot: _receiver.snapshot,
              statusMessage: _receiver.statusMessage,
              forceBlank: _receiver.isBlankedOrSafe,
            );
          },
        ),
      ),
    );
  }
}

/// Private teacher-side Classroom Display presenter panel.
///
/// Owns the authoritative [ClassroomDisplayPublisherController], shows sync
/// revision + renderer ack + latency telemetry, provides Timer & Picker
/// controls, and offers a toggleable 16:9 WYSIWYG mini-preview using the exact
/// same [ClassroomDisplayStage] widget.
class ClassroomDisplayPresenterPanel extends StatefulWidget {
  const ClassroomDisplayPresenterPanel({
    super.key,
    required this.controller,
    required this.studentDisplayLabels,
    this.onOpenDisplayWindow,
  });

  final ClassroomDisplayPublisherController controller;
  final List<String> studentDisplayLabels;
  final VoidCallback? onOpenDisplayWindow;

  @override
  State<ClassroomDisplayPresenterPanel> createState() =>
      _ClassroomDisplayPresenterPanelState();
}

class _ClassroomDisplayPresenterPanelState
    extends State<ClassroomDisplayPresenterPanel> {
  bool _showVisualPreview = true;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final snap = ctrl.snapshot;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cast_for_education_rounded),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Classroom Display Presenter',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Chip(
                      label: Text(
                        ctrl.sessionEnded
                            ? 'Ended'
                            : (ctrl.isSyncedToLatest
                                ? 'Synced · rev ${snap.revision}'
                                : (ctrl.displayConnected
                                    ? 'Updating · rev ${snap.revision}'
                                    : 'Waiting for display')),
                      ),
                    ),
                    if (ctrl.lastAckLatencyMs != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        '${ctrl.lastAckLatencyMs} ms',
                        key: const ValueKey('presenter-ack-latency'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (widget.onOpenDisplayWindow != null)
                      FilledButton.icon(
                        onPressed: widget.onOpenDisplayWindow,
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Open Classroom Display'),
                      ),
                    OutlinedButton.icon(
                      onPressed: ctrl.showTimer,
                      icon: const Icon(Icons.timer_outlined, size: 18),
                      label: const Text('Timer'),
                    ),
                    OutlinedButton.icon(
                      onPressed: snap.timer.isRunning
                          ? ctrl.pauseTimer
                          : ctrl.startTimer,
                      icon: Icon(
                        snap.timer.isRunning
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 18,
                      ),
                      label: Text(snap.timer.isRunning ? 'Pause' : 'Start'),
                    ),
                    OutlinedButton.icon(
                      onPressed: ctrl.resetTimer,
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: const Text('Reset'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => ctrl.runPicker(
                        displayLabels: widget.studentDisplayLabels,
                        reduceMotion: true,
                      ),
                      icon: const Icon(Icons.person_search_outlined, size: 18),
                      label: const Text('Pick Student'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => ctrl.setBlanked(!snap.blanked),
                      icon: Icon(
                        snap.blanked
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                        size: 18,
                      ),
                      label: Text(snap.blanked ? 'Resume Display' : 'Blank'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          setState(() => _showVisualPreview = !_showVisualPreview),
                      icon: const Icon(Icons.preview_outlined, size: 18),
                      label: Text(
                        _showVisualPreview ? 'Hide Preview' : 'Show Preview',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: ctrl.endSession,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text('End Session'),
                    ),
                  ],
                ),
                if (_showVisualPreview) ...[
                  const SizedBox(height: 12),
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: ClassroomDisplayStage(
                        snapshot: snap,
                        statusMessage: snap.blanked
                            ? 'Display blanked'
                            : 'Classroom Display Standby',
                        forceBlank: ctrl.sessionEnded,
                        isPreview: true,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
