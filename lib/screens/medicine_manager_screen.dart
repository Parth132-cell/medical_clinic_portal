// lib/screens/medicine_manager_screen.dart
//
// Doctor-facing screen to manage the clinic's medicine list.
// ── Features ──────────────────────────────────────────────
//  • Type a medicine name → Add → saved to Firebase instantly
//  • Live list from Firebase (StreamBuilder)
//  • Delete any medicine with swipe or delete button
//  • Duplicate detection (case-insensitive)
//  • Search/filter the list
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import '../services/medicine_service.dart';

// ─── App colours (mirrors AppColors in main.dart) ─────────────────────────────
class _C {
  static const primary = Color(0xFF2D5BFF);
  static const primaryLight = Color(0xFFF0F4FF);
  static const success = Color(0xFF00B894);
  static const successLight = Color(0xFFE8F8F5);
  static const warning = Color(0xFFFF6B35);
  static const error = Color(0xFFE74C3C);
  static const errorLight = Color(0xFFFDEDED);
  static const textPrimary = Color(0xFF1F2937);
  static const textSecondary = Color(0xFF6B7280);
  static const border = Color(0xFFE5E7EB);
  static const background = Color(0xFFF8F9FF);
  static const surface = Color(0xFFFFFFFF);
}

// ─────────────────────────────────────────────────────────────────────────────
class MedicineManagerScreen extends StatefulWidget {
  const MedicineManagerScreen({super.key, required this.clinicCode});
  final String clinicCode;

  @override
  State<MedicineManagerScreen> createState() => _MedicineManagerScreenState();
}

class _MedicineManagerScreenState extends State<MedicineManagerScreen> {
  late final MedicineService _service;
  final _nameController = TextEditingController();
  final _searchController = TextEditingController();
  final _focusNode = FocusNode();

  bool _isAdding = false;
  String? _addError;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _service = MedicineService(clinicCode: widget.clinicCode);
    _searchController.addListener(
      () => setState(
        () => _searchQuery = _searchController.text.trim().toLowerCase(),
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ── Add medicine ──────────────────────────────────────────────────────────
  Future<void> _add() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _addError = 'Please enter a medicine name.');
      return;
    }
    setState(() {
      _isAdding = true;
      _addError = null;
    });
    try {
      await _service.addMedicine(name);
      _nameController.clear();
      _focusNode.requestFocus();
      if (mounted) {
        _showSnack('$name added successfully', _C.success);
      }
    } catch (e) {
      setState(() => _addError = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isAdding = false);
    }
  }

  // ── Delete medicine ───────────────────────────────────────────────────────
  Future<void> _delete(MedicineEntry entry) async {
    final confirmed = await _confirmDelete(entry.name);
    if (!confirmed) return;
    try {
      await _service.deleteMedicine(entry.key);
      if (mounted) _showSnack('${entry.name} removed', _C.warning);
    } catch (e) {
      if (mounted) _showSnack('Failed to delete: $e', _C.error);
    }
  }

  Future<bool> _confirmDelete(String name) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text('Remove Medicine'),
            content: Text(
              'Remove "$name" from the medicine list?\n\nThis will affect future prescriptions.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _C.error),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showSnack(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _C.background,
      appBar: AppBar(
        title: const Text('Medicine Manager'),
        backgroundColor: _C.primary,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
      ),
      body: Column(
        children: [
          // ── Add medicine input panel ────────────────────────────────────
          _buildAddPanel(),

          // ── Search bar ─────────────────────────────────────────────────
          _buildSearchBar(),

          // ── Live medicine list ──────────────────────────────────────────
          Expanded(child: _buildMedicineList()),
        ],
      ),
    );
  }

  // ── Add panel ─────────────────────────────────────────────────────────────
  Widget _buildAddPanel() {
    return Container(
      color: _C.surface,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add New Medicine',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: _C.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Input field
              Expanded(
                child: TextField(
                  controller: _nameController,
                  focusNode: _focusNode,
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) => _add(),
                  onChanged: (_) {
                    if (_addError != null) setState(() => _addError = null);
                  },
                  decoration: InputDecoration(
                    hintText: 'e.g. Paracetamol 500mg',
                    prefixIcon: const Icon(
                      Icons.medication_outlined,
                      color: _C.primary,
                    ),
                    errorText: _addError,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _C.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _C.primary, width: 2),
                    ),
                    filled: true,
                    fillColor: _C.background,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Add button
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _isAdding ? null : _add,
                  style: FilledButton.styleFrom(
                    backgroundColor: _C.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  icon: _isAdding
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.add),
                  label: Text(_isAdding ? 'Adding…' : 'Add'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Search bar ────────────────────────────────────────────────────────────
  Widget _buildSearchBar() {
    return Container(
      color: _C.surface,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: 'Search medicines…',
          prefixIcon: const Icon(
            Icons.search,
            color: _C.textSecondary,
            size: 20,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _C.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _C.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _C.primary),
          ),
          filled: true,
          fillColor: _C.background,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          isDense: true,
        ),
      ),
    );
  }

  // ── Live list ─────────────────────────────────────────────────────────────
  Widget _buildMedicineList() {
    return StreamBuilder<List<MedicineEntry>>(
      stream: _service.medicinesStream(),
      builder: (context, snapshot) {
        // Loading
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: _C.primary),
          );
        }

        // Error
        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Error loading medicines: ${snapshot.error}',
              style: const TextStyle(color: _C.error),
            ),
          );
        }

        final all = snapshot.data ?? [];

        // Filter by search
        final filtered = _searchQuery.isEmpty
            ? all
            : all
                  .where((m) => m.name.toLowerCase().contains(_searchQuery))
                  .toList();

        // Empty state
        if (all.isEmpty) {
          return _buildEmptyState();
        }

        if (filtered.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.search_off, size: 48, color: _C.textSecondary),
                const SizedBox(height: 12),
                Text(
                  'No medicines match "$_searchQuery"',
                  style: const TextStyle(color: _C.textSecondary),
                ),
              ],
            ),
          );
        }

        return Column(
          children: [
            // Count badge
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: _C.primaryLight,
              child: Text(
                _searchQuery.isEmpty
                    ? '${all.length} medicine${all.length == 1 ? '' : 's'} in list'
                    : '${filtered.length} of ${all.length} medicines',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _C.primary,
                ),
              ),
            ),

            // Scrollable list
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 12,
                ),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final entry = filtered[index];
                  return _MedicineTile(
                    entry: entry,
                    index: index,
                    onDelete: () => _delete(entry),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  // ── Empty state ───────────────────────────────────────────────────────────
  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: const BoxDecoration(
              color: _C.primaryLight,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.medication_outlined,
              size: 40,
              color: _C.primary,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'No medicines added yet',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _C.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Type a medicine name above and tap Add\nto build your clinic\'s medicine list.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: _C.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ─── Individual medicine tile ─────────────────────────────────────────────────
class _MedicineTile extends StatelessWidget {
  const _MedicineTile({
    required this.entry,
    required this.index,
    required this.onDelete,
  });

  final MedicineEntry entry;
  final int index;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: Key(entry.key),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onDelete();
        return false; // We handle removal via Firebase stream
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: _C.errorLight,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.delete_outline, color: _C.error),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: _C.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _C.border),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 2,
          ),
          leading: Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: _C.primaryLight,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              '${index + 1}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _C.primary,
              ),
            ),
          ),
          title: Text(
            entry.name,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: _C.textPrimary,
            ),
          ),
          subtitle: const Text(
            'Swipe left to remove',
            style: TextStyle(fontSize: 11, color: _C.textSecondary),
          ),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline, color: _C.error, size: 20),
            tooltip: 'Remove medicine',
            onPressed: onDelete,
          ),
        ),
      ),
    );
  }
}
