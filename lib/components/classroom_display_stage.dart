import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gradeflow/models/classroom_display_snapshot.dart';

/// Pure, stateless, student-safe Classroom Display stage.
///
/// Renders ONLY allowlisted fields from [ClassroomDisplaySnapshot] with zero
/// Provider/Auth/Firestore dependencies. Used both in the isolated
/// [DisplayOnlyApp] window and inside the teacher's optional 16:9 WYSIWYG
/// presenter mini-preview.
class ClassroomDisplayStage extends StatefulWidget {
  const ClassroomDisplayStage({
    super.key,
    required this.snapshot,
    this.statusMessage = 'Classroom Display',
    this.forceBlank = false,
    this.isPreview = false,
  });

  final ClassroomDisplaySnapshot snapshot;
  final String statusMessage;
  final bool forceBlank;
  final bool isPreview;

  @override
  State<ClassroomDisplayStage> createState() => _ClassroomDisplayStageState();
}

class _ClassroomDisplayStageState extends State<ClassroomDisplayStage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant ClassroomDisplayStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.timer.isRunning != widget.snapshot.timer.isRunning ||
        oldWidget.snapshot.mode != widget.snapshot.mode ||
        oldWidget.forceBlank != widget.forceBlank) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    _tick?.cancel();
    final needsTick = !widget.forceBlank &&
        !widget.snapshot.isSafeBlankOrEnded &&
        widget.snapshot.mode == ClassroomDisplayMode.timer &&
        widget.snapshot.timer.isRunning;
    if (needsTick) {
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = widget.snapshot;
    final showBlank = widget.forceBlank || snap.isSafeBlankOrEnded;

    return Container(
      key: const ValueKey('classroom-display-stage'),
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: showBlank
              ? const [Color(0xFF0B111A), Color(0xFF131D2B)]
              : _themeGradient(snap.timer.theme),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(widget.isPreview ? 16 : 32),
          child: showBlank
              ? _buildStandby(context)
              : switch (snap.mode) {
                  ClassroomDisplayMode.timer => _buildTimer(context, snap),
                  ClassroomDisplayMode.picker => _buildPicker(context, snap),
                  ClassroomDisplayMode.standby ||
                  ClassroomDisplayMode.ended =>
                    _buildStandby(context),
                },
        ),
      ),
    );
  }

  Widget _buildStandby(BuildContext context) {
    return Center(
      key: const ValueKey('classroom-display-standby'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cast_for_education_rounded,
            size: widget.isPreview ? 36 : 64,
            color: const Color(0xFF60A5FA),
          ),
          SizedBox(height: widget.isPreview ? 10 : 20),
          Text(
            'Classroom Display',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: widget.isPreview ? 18 : 34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          SizedBox(height: widget.isPreview ? 6 : 12),
          Text(
            widget.statusMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: const Color(0xFF94A3B8),
              fontSize: widget.isPreview ? 12 : 18,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimer(BuildContext context, ClassroomDisplaySnapshot snap) {
    final remaining = snap.timer.effectiveRemainingSeconds();
    final mins = (remaining ~/ 60).toString().padLeft(2, '0');
    final secs = (remaining % 60).toString().padLeft(2, '0');
    final progress = snap.timer.durationSeconds > 0
        ? (remaining / snap.timer.durationSeconds).clamp(0.0, 1.0)
        : 0.0;

    return Center(
      key: const ValueKey('classroom-display-timer'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (snap.classTitle.isNotEmpty)
            Text(
              snap.classTitle,
              style: TextStyle(
                color: const Color(0xFF93C5FD),
                fontSize: widget.isPreview ? 12 : 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (snap.timer.activityLabel.isNotEmpty) ...[
            SizedBox(height: widget.isPreview ? 4 : 8),
            Text(
              snap.timer.activityLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: widget.isPreview ? 14 : 26,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          SizedBox(height: widget.isPreview ? 10 : 24),
          Text(
            '$mins:$secs',
            key: const ValueKey('classroom-display-timer-readout'),
            style: TextStyle(
              color: remaining == 0 ? const Color(0xFFFCA5A5) : Colors.white,
              fontSize: widget.isPreview ? 42 : 128,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
              height: 1.0,
            ),
          ),
          SizedBox(height: widget.isPreview ? 10 : 24),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.isPreview ? 220 : 520),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: widget.isPreview ? 6 : 12,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                valueColor: AlwaysStoppedAnimation<Color>(
                  snap.timer.isRunning
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFFFBBF24),
                ),
              ),
            ),
          ),
          SizedBox(height: widget.isPreview ? 6 : 14),
          Text(
            remaining == 0
                ? 'Time is up'
                : (snap.timer.isRunning ? 'Running' : 'Paused'),
            style: TextStyle(
              color: const Color(0xFFCBD5E1),
              fontSize: widget.isPreview ? 11 : 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPicker(BuildContext context, ClassroomDisplaySnapshot snap) {
    final label = snap.picker.selectedLabel ?? 'Ready to pick';
    return Center(
      key: const ValueKey('classroom-display-picker'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (snap.classTitle.isNotEmpty)
            Text(
              snap.classTitle,
              style: TextStyle(
                color: const Color(0xFF93C5FD),
                fontSize: widget.isPreview ? 12 : 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          SizedBox(height: widget.isPreview ? 4 : 10),
          Text(
            snap.picker.title,
            style: TextStyle(
              color: const Color(0xFFCBD5E1),
              fontSize: widget.isPreview ? 13 : 24,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: widget.isPreview ? 12 : 28),
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: EdgeInsets.symmetric(
              horizontal: widget.isPreview ? 20 : 56,
              vertical: widget.isPreview ? 14 : 36,
            ),
            decoration: BoxDecoration(
              color: snap.picker.isAnimating
                  ? const Color(0xFF1E3A5F)
                  : const Color(0xFF16324F),
              borderRadius: BorderRadius.circular(widget.isPreview ? 14 : 28),
              border: Border.all(
                color: snap.picker.isAnimating
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF60A5FA),
                width: widget.isPreview ? 1.5 : 3,
              ),
            ),
            child: Text(
              label,
              key: const ValueKey('classroom-display-picker-label'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: widget.isPreview ? 24 : 72,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SizedBox(height: widget.isPreview ? 8 : 18),
          Text(
            snap.picker.isAnimating ? 'Choosing…' : 'Selected',
            style: TextStyle(
              color: const Color(0xFF94A3B8),
              fontSize: widget.isPreview ? 11 : 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  List<Color> _themeGradient(String theme) {
    return switch (theme) {
      'Ocean' => const [Color(0xFF0A2239), Color(0xFF134074)],
      'Sunset' => const [Color(0xFF2B122E), Color(0xFF6B2737)],
      'Examination' => const [Color(0xFF111827), Color(0xFF1F2937)],
      'Arcade' => const [Color(0xFF1A103D), Color(0xFF311B6E)],
      _ => const [Color(0xFF0F172A), Color(0xFF1E293B)],
    };
  }
}
