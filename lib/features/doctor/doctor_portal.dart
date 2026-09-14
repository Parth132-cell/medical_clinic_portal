// lib/features/doctor/doctor_portal.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Doctor shell with its tab bar.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../screens/medicine_manager_screen.dart';
import '../../screens/patient_report_screen.dart';
import '../../features/appointments/appointments_screen.dart';
import '../../features/clinic/clinic_admin_screen.dart';
import '../../features/doctor/doctor_dashboard.dart';
import '../../features/doctor/doctor_patients_tab.dart';
import '../../features/prescriptions/medicine_row.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DOCTOR PORTAL
// ─────────────────────────────────────────────────────────────────────────────
class DoctorPortal extends StatefulWidget {
  const DoctorPortal({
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
  State<DoctorPortal> createState() => _DoctorPortalState();
}

class _DoctorPortalState extends State<DoctorPortal>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _customFeeController = TextEditingController();
  String? _selectedRecordId;
  final List<MedicineEntryDraft> _medicineDraft = [];
  String _selectedFeeMode = '500';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _notesController.dispose();
    _customFeeController.dispose();
    super.dispose();
  }

  void _selectRecord(PatientRecord record) {
    setState(() {
      _selectedRecordId = record.id;
      _notesController.text = record.prescription?.doctorNotes ?? '';
      _medicineDraft
        ..clear()
        ..addAll(
          (record.prescription?.medicines ?? []).map(
            (m) => MedicineEntryDraft(medicine: m.name, dosage: m.dosage),
          ),
        );
      _selectedFeeMode =
          record.prescription?.consultationFee.toStringAsFixed(0) ?? '500';
      _customFeeController.clear();
    });
    _tabController.animateTo(1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Doctor Portal'),
        actions: [
          if (widget.session.can(Permission.appointmentView))
            IconButton(
              icon: const Icon(Icons.event_note_outlined),
              tooltip: 'Appointments',
              onPressed: () => openAppointments(context, widget.session),
            ),
          IconButton(
            icon: const Icon(Icons.medication_outlined),
            tooltip: 'Medicine Manager',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MedicineManagerScreen(
                  clinicCode: widget.controller.clinicId,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.assessment_outlined),
            tooltip: 'Patient Report',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    PatientReportScreen(controller: widget.controller),
              ),
            ),
          ),
          // Hidden rather than disabled for a role that cannot administer the
          // clinic — a disabled button invites someone to go looking for the
          // permission. The screen and every repository call behind it check
          // again regardless.
          if (widget.session.can(Permission.clinicViewSettings))
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Clinic, doctors and staff',
              onPressed: () => openClinicAdmin(context, widget.session),
            ),
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: 'Switch to Receptionist',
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
            Tab(icon: Icon(Icons.medical_services_outlined), text: 'Patients'),
          ],
        ),
      ),
      body: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          // A failed PDF upload used to vanish into a debugPrint. Surface it
          // once, non-blockingly: the prescription itself was saved, so this is
          // a warning rather than an error.
          final warning = widget.controller.pdfUploadWarning;
          if (warning != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(warning),
                  backgroundColor: AppColors.warning,
                  duration: const Duration(seconds: 6),
                ),
              );
              widget.controller.clearPdfUploadWarning();
            });
          }
          return TabBarView(
          controller: _tabController,
          children: [
            DoctorDashboard(controller: widget.controller),
            DoctorPatientsTab(
              controller: widget.controller,
              selectedRecordId: _selectedRecordId,
              medicineDraft: _medicineDraft,
              notesController: _notesController,
              selectedFeeMode: _selectedFeeMode,
              customFeeController: _customFeeController,
              onFeeChanged: (v) => setState(() => _selectedFeeMode = v),
              onRecordSelected: _selectRecord,
              onMedicineChanged: () => setState(() {}),
            ),
          ],
          );
        },
      ),
    );
  }
}
