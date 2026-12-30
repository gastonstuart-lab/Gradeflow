import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_theme.dart';
import 'package:gradeflow/services/authenticated_equipment_gateway.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

import 'shared_equipment_pilot.dart';

/// The staging view uses the normal signed-in account. Auth changes discard
/// all screen state, including cached bookings and pending operation closures.
class AuthenticatedEquipmentStaging extends StatelessWidget {
  const AuthenticatedEquipmentStaging({
    super.key,
    required this.date,
    required this.period,
    this.initialClassId,
    this.embedded = false,
  });

  final String? date, initialClassId;
  final int period;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ambient = equipmentShowsWorkspaceWallpaper(context);
    if (!AuthenticatedEquipmentGateway.available) {
      return Scaffold(
        backgroundColor: equipmentScaffoldColor(context, dark),
        body: Center(
          child: equipmentCard(
            dark: dark,
            frosted: ambient,
            child: const Text('Equipment Centre is unavailable.'),
          ),
        ),
      );
    }
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null) {
          return Scaffold(
            backgroundColor: equipmentScaffoldColor(context, dark),
            body: Center(
              child: equipmentCard(
                dark: dark,
                frosted: ambient,
                child: Text(
                  snapshot.connectionState == ConnectionState.waiting
                      ? 'Checking signed-in account…'
                      : 'Sign in to open Equipment Centre.',
                ),
              ),
            ),
          );
        }
        return _EquipmentSessionView(
          key: ValueKey(user.uid),
          uid: user.uid,
          date: date,
          period: period,
          initialClassId: initialClassId,
          embedded: embedded,
        );
      },
    );
  }
}

class _EquipmentSessionView extends StatefulWidget {
  const _EquipmentSessionView({
    super.key,
    required this.uid,
    required this.date,
    required this.period,
    this.initialClassId,
    this.embedded = false,
  });

  final String uid;
  final String? date, initialClassId;
  final int period;
  final bool embedded;

  @override
  State<_EquipmentSessionView> createState() => _EquipmentSessionViewState();
}

class _EquipmentSessionViewState extends State<_EquipmentSessionView> {
  late Future<EquipmentStagingSession> session =
      AuthenticatedEquipmentGateway(widget.uid).open();
  bool? adminMode;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ambient = equipmentShowsWorkspaceWallpaper(context);
    return FutureBuilder<EquipmentStagingSession>(
      future: session,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: equipmentScaffoldColor(context, dark),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final value = snapshot.data;
        if (value == null || snapshot.hasError) {
          return Scaffold(
            backgroundColor: equipmentScaffoldColor(context, dark),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: equipmentCard(
                  dark: dark,
                  frosted: ambient,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 32,
                        color: OSColors.coral,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        snapshot.error is SharedEquipmentFailure
                            ? (snapshot.error as SharedEquipmentFailure).message
                            : 'Equipment Centre is unavailable for this account.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: () => setState(() {
                          session =
                              AuthenticatedEquipmentGateway(widget.uid).open();
                          adminMode = null;
                        }),
                        child: const Text('Check access again'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        final selected = adminMode ?? (!value.teacher);
        return Column(
          children: [
            if (value.teacher && value.administrator)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: equipmentChromeColor(context, dark),
                  border: Border(
                    bottom: BorderSide(
                      color: ambient
                          ? Colors.white.withValues(alpha: dark ? 0.12 : 0.25)
                          : OSColors.border(dark),
                    ),
                  ),
                ),
                child: Center(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.school_outlined, size: 17),
                        label: Text('Teacher booking'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.admin_panel_settings_outlined, size: 17),
                        label: Text('Administrator'),
                      ),
                    ],
                    selected: {selected},
                    onSelectionChanged: (choice) =>
                        setState(() => adminMode = choice.single),
                  ),
                ),
              ),
            Expanded(
              child: SharedEquipmentPilot(
                key: ValueKey(selected),
                date: widget.date ?? value.schoolToday,
                period: widget.period,
                initialClassId: widget.initialClassId,
                authenticatedGateway: value.gateway,
                authenticatedAdministrator: selected,
                embedded: widget.embedded,
              ),
            ),
          ],
        );
      },
    );
  }
}
