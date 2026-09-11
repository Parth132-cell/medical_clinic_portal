// lib/features/clinic/clinic_admin_screen.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The clinic administration hub: Clinic · Doctors · Staff.
//
//  ONE SCREEN, THREE TABS, BECAUSE THEY ARE ONE JOB:
//    Setting a clinic up means filling in its details, listing its doctors and
//    giving its people logins. Splitting that across three entry points in the
//    portal would make each feel optional; together they read as a checklist.
//
//  GUARDED AT THE DOOR AND AT THE DATABASE:
//    The route checks `clinicViewSettings` so the wrong role never lands here,
//    and each repository call re-checks its own permission. The first is a
//    courtesy, the second is the control.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/failure_view.dart';
import 'clinic_settings_tab.dart';
import 'doctor_registry_tab.dart';
import 'staff_accounts_tab.dart';

/// Pushes the hub.
Future<void> openClinicAdmin(BuildContext context, Session session) {
  return Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ClinicAdminScreen(session: session)),
  );
}

class ClinicAdminScreen extends StatelessWidget {
  const ClinicAdminScreen({super.key, required this.session});

  final Session session;

  /// Shown if the hub is somehow reached without permission — a deep link, a
  /// stale entry point, or a role that changed while the screen was open.
  /// [FailureView] renders a permission failure without a retry button, which
  /// is right: a second attempt would be refused identically.
  static const AppFailure _denied = AppFailure.permission(
    'Your role does not include clinic administration. Ask a clinic admin for '
    'access.',
  );

  @override
  Widget build(BuildContext context) {
    if (!session.can(Permission.clinicViewSettings)) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Clinic')),
        body: const FailureView(error: _denied),
      );
    }

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Clinic administration'),
          bottom: const TabBar(
            tabs: [
              Tab(
                icon: Icon(Icons.business_outlined, size: 20),
                text: 'Clinic',
              ),
              Tab(
                icon: Icon(Icons.local_hospital_outlined, size: 20),
                text: 'Doctors',
              ),
              Tab(icon: Icon(Icons.group_outlined, size: 20), text: 'Staff'),
            ],
          ),
        ),
        body: SafeArea(
          child: Center(
            // The hub is dense in a tablet or desktop window. Capping the width
            // stops a text field stretching to 1,400 pixels, which is the one
            // thing that makes a Flutter app look like a resized phone.
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: TabBarView(
                children: [
                  ClinicSettingsTab(session: session),
                  DoctorRegistryTab(session: session),
                  StaffAccountsTab(session: session),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
