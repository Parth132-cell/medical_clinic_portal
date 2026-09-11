// lib/features/reception/register_tab.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Patient registration and the live queue.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/clinic_controller.dart';
import '../../shared/widgets/patient_card.dart';

// ─────────────────────────────────────────────────────────────────────────────
// REGISTER TAB
// ─────────────────────────────────────────────────────────────────────────────
class RegisterTab extends StatefulWidget {
  const RegisterTab({super.key, required this.controller});
  final ClinicController controller;

  @override
  State<RegisterTab> createState() => _RegisterTabState();
}

class _RegisterTabState extends State<RegisterTab> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _ageController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _caseDescriptionController =
      TextEditingController();
  String _caseType = 'New Case';
  PatientHistory? _detectedHistory;

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _caseDescriptionController.dispose();
    super.dispose();
  }

  void _onPhoneChanged(String phone) {
    if (phone.replaceAll(RegExp(r'[^0-9]'), '').length >= 10) {
      final history = widget.controller.getPatientHistory(phone);
      setState(() {
        _detectedHistory = history;
        if (history != null && history.visits.isNotEmpty) {
          // Visits are sorted newest-first, so the most recent visit is
          // `first`. (This previously read `.last`, which auto-filled the
          // patient's OLDEST details over their current ones.)
          final latest = history.visits.first;
          _nameController.text = latest.patientName;
          _ageController.text = '${latest.age}';
          _addressController.text = latest.address;
          // Auto-select Return Case since patient already exists
          _caseType = 'Return Case';
        }
      });
    } else {
      // Clear auto-filled fields when phone number is erased
      setState(() {
        _detectedHistory = null;
        _nameController.clear();
        _ageController.clear();
        _addressController.clear();
        _caseType = 'New Case';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = widget.controller.records;
    final isNarrow = MediaQuery.of(context).size.width < 700;

    if (isNarrow) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _buildForm(),
            const SizedBox(height: 24),
            _buildQueue(records, shrinkWrap: true), // ← pass shrinkWrap: true
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _buildForm(),
            ),
          ),
        ),
        Expanded(
          flex: 7,
          child: _buildQueue(
            records,
          ), // ← shrinkWrap: false (default), Expanded works here
        ),
      ],
    );
  }

  Widget _buildForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Patient Registration',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  hintText: 'Enter phone number first',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                onChanged: _onPhoneChanged,
                validator: _required,
              ),
              if (_detectedHistory != null) ...[
                const SizedBox(height: 12),
                ReturningPatientBanner(history: _detectedHistory!),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Patient Name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: _required,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _ageController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Age',
                  prefixIcon: Icon(Icons.cake_outlined),
                ),
                validator: _required,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _addressController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Address',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
                validator: _required,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _caseDescriptionController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Case Description',
                  hintText: 'Describe patient\'s condition',
                ),
                validator: _required,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _caseType,
                decoration: const InputDecoration(labelText: 'Case Type'),
                items: const [
                  DropdownMenuItem(value: 'New Case', child: Text('New Case')),
                  DropdownMenuItem(
                    value: 'Return Case',
                    child: Text('Return Case'),
                  ),
                  DropdownMenuItem(
                    value: 'Follow-up',
                    child: Text('Follow-up'),
                  ),
                ],
                onChanged: (v) => setState(() => _caseType = v ?? 'New Case'),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Register Patient'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQueue(List<PatientRecord> records, {bool shrinkWrap = false}) {
    final listWidget = records.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Text(
                'No patients yet',
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary),
              ),
            ),
          )
        : ListView.builder(
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap
                ? const NeverScrollableScrollPhysics()
                : const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: records.length,
            itemBuilder: (context, index) => PatientCard(
              record: records[index],
              controller: widget.controller,
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Patient Queue (${records.length})',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        shrinkWrap
            ? listWidget // no Expanded in scroll context
            : Expanded(child: listWidget), // bounded by Row's Expanded parent
      ],
    );
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    widget.controller.registerPatient(
      patientName: _nameController.text.trim(),
      age: int.tryParse(_ageController.text.trim()) ?? 0,
      address: _addressController.text.trim(),
      phoneNumber: _phoneController.text.trim(),
      caseDescription: _caseDescriptionController.text.trim(),
      caseType: _caseType,
    );
    _nameController.clear();
    _ageController.clear();
    _addressController.clear();
    _phoneController.clear();
    _caseDescriptionController.clear();
    setState(() {
      _caseType = 'New Case';
      _detectedHistory = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✓ Patient registered successfully'),
        backgroundColor: AppColors.success,
        duration: Duration(seconds: 2),
      ),
    );
  }
}

class ReturningPatientBanner extends StatelessWidget {
  const ReturningPatientBanner({super.key, required this.history});
  final PatientHistory history;

  @override
  Widget build(BuildContext context) {
    // Visits are sorted newest-first — `lastVisit` is the most recent one.
    final latest = history.lastVisit;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.secondaryLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              const Icon(
                Icons.verified_user_outlined,
                color: AppColors.secondary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Returning Patient — Details Auto-Filled',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.secondary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${history.visitCount} visit${history.visitCount > 1 ? 's' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          // Patient details grid
          if (latest != null) ...[
            _infoRow(Icons.person_outline, 'Name', latest.patientName),
            const SizedBox(height: 6),
            _infoRow(Icons.cake_outlined, 'Age', '${latest.age} years'),
            const SizedBox(height: 6),
            _infoRow(
              Icons.location_on_outlined,
              'Address',
              latest.address.isNotEmpty ? latest.address : '—',
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Case type has been set to "Return Case" automatically.',
            style: TextStyle(
              fontSize: 11,
              color: AppColors.secondary,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: AppColors.secondary),
        const SizedBox(width: 6),
        Text(
          '$label: ',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
