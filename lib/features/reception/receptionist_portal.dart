// lib/features/reception/receptionist_portal.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Receptionist shell with its tab bar.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../features/appointments/appointments_screen.dart';
import '../../features/clinic/clinic_admin_screen.dart';
import '../../features/reception/receptionist_dashboard.dart';
import '../../features/reception/register_tab.dart';
import '../../features/reception/follow_ups_tab.dart';

// ─────────────────────────────────────────────────────────────────────────────
// RECEPTIONIST PORTAL
// ─────────────────────────────────────────────────────────────────────────────
class ReceptionistPortal extends StatefulWidget {
  const ReceptionistPortal({
    super.key,
    required this.controller,
    required this.session,
    required this.onLock,
    required this.onSwitchRole,
  });
  final ClinicController controller;
  final Session session;
  final VoidCallback onLock;
  final VoidCallback onSwitchRole;

  @override
  State<ReceptionistPortal> createState() => _ReceptionistPortalState();
}

class _ReceptionistPortalState extends State<ReceptionistPortal>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Receptionist Portal'),
        actions: [
          // Hidden rather than disabled for a role that cannot see the book,
          // matching how the settings button below behaves.
          if (widget.session.can(Permission.appointmentView))
            IconButton(
              icon: const Icon(Icons.event_note_outlined),
              tooltip: 'Appointments',
              onPressed: () => openAppointments(context, widget.session),
            ),
          // Hidden rather than disabled for a role that cannot administer the
          // clinic. A legacy receptionist device does not see this; a named
          // clinic-admin account signed in at the front desk does.
          if (widget.session.can(Permission.clinicViewSettings))
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Clinic, doctors and staff',
              onPressed: () => openClinicAdmin(context, widget.session),
            ),
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: 'Switch to Doctor',
            onPressed: widget.onSwitchRole,
          ),
          IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: 'Lock',
            onPressed: widget.onLock,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_outlined), text: 'Dashboard'),
            Tab(icon: Icon(Icons.person_add_outlined), text: 'Register'),
            Tab(icon: Icon(Icons.event_repeat_outlined), text: 'Follow-ups'),
          ],
        ),
      ),
      body: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          // A token issued from a local count may collide with one another
          // device already handed out, and only a human at the desk can tell.
          // Shown here rather than at the register tab because the receptionist
          // may well have moved to the dashboard by the time it resolves.
          // Mirrors how `DoctorPortal` surfaces a failed PDF upload.
          final warning = widget.controller.tokenWarning;
          if (warning != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(warning),
                  backgroundColor: AppColors.warning,
                  duration: const Duration(seconds: 8),
                ),
              );
              widget.controller.clearTokenWarning();
            });
          }
          return TabBarView(
            controller: _tabController,
            children: [
              ReceptionistDashboard(controller: widget.controller),
              RegisterTab(controller: widget.controller),
              FollowUpsTab(controller: widget.controller),
            ],
          );
        },
      ),
    );
  }
}
