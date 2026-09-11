// lib/services/medicine_service.dart
//
// Simple Firebase Realtime Database CRUD for clinic medicines.
// Firebase path: /clinics/{clinicCode}/medicines/{pushId} = "Medicine Name"
//
// No packages beyond firebase_database needed.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:firebase_database/firebase_database.dart';

import '../data/firebase_paths.dart';

class MedicineService {
  MedicineService({required this.clinicCode});
  final String clinicCode;

  // Path built by FirebasePaths, not interpolated here — one place owns the
  // `clinics/{id}/…` prefix, and it rejects an empty clinic code instead of
  // quietly reading the unscoped node `clinics//medicines`.
  DatabaseReference get _ref => FirebasePaths.medicines(clinicCode);

  // ── Add a medicine ─────────────────────────────────────────────────────────
  Future<void> addMedicine(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw Exception('Medicine name cannot be empty.');

    // Check for duplicate (case-insensitive)
    final existing = await fetchMedicines();
    final isDuplicate = existing.any(
      (m) => m.name.toLowerCase() == trimmed.toLowerCase(),
    );
    if (isDuplicate) throw Exception('"$trimmed" already exists in the list.');

    await _ref.push().set(trimmed);
  }

  // ── Delete a medicine by its Firebase key ─────────────────────────────────
  Future<void> deleteMedicine(String key) async {
    await _ref.child(key).remove();
  }

  // ── Fetch once ─────────────────────────────────────────────────────────────
  Future<List<MedicineEntry>> fetchMedicines() async {
    final snap = await _ref.get();
    return _snapToList(snap);
  }

  // ── Live stream ────────────────────────────────────────────────────────────
  Stream<List<MedicineEntry>> medicinesStream() {
    return _ref.onValue.map((event) => _snapToList(event.snapshot));
  }

  // ── Parse snapshot ─────────────────────────────────────────────────────────
  List<MedicineEntry> _snapToList(DataSnapshot snap) {
    final data = snap.value;
    if (data == null) return [];

    if (data is Map) {
      final entries = data.entries
          .where((e) => e.value != null && e.value.toString().isNotEmpty)
          .map(
            (e) =>
                MedicineEntry(key: e.key.toString(), name: e.value.toString()),
          )
          .toList();
      entries.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return entries;
    }

    // Legacy array format (from old Excel upload)
    if (data is List) {
      return data
          .asMap()
          .entries
          .where((e) => e.value != null && e.value.toString().isNotEmpty)
          .map((e) => MedicineEntry(key: '${e.key}', name: e.value.toString()))
          .toList();
    }

    return [];
  }

  // ── Stream of just the names (for dropdown) ────────────────────────────────
  Stream<List<String>> medicineNamesStream() {
    return medicinesStream().map((list) => list.map((e) => e.name).toList());
  }
}

// ─── Data model ───────────────────────────────────────────────────────────────
class MedicineEntry {
  MedicineEntry({required this.key, required this.name});
  final String key; // Firebase push key
  final String name; // Medicine name string
}
