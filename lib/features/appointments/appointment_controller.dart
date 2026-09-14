// lib/features/appointments/appointment_controller.dart
// ─────────────────────────────────────────────────────────────────────────────
//  State for the appointment book.
//
//  ChangeNotifier + AnimatedBuilder, matching `ClinicController`. No state
//  management package is introduced: the existing app has none, and adding one
//  for a single screen would mean two competing patterns in the same codebase.
//
//  ONE SUBSCRIPTION, SWITCHED ON DATE CHANGE:
//    The book is potentially years long, so the controller holds exactly one
//    day (or one range) at a time and re-subscribes when the selected date
//    moves. Each re-subscription cancels the previous listener first —
//    forgetting that is how a screen ends up with a listener per date the user
//    tapped, all still firing.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission_matrix.dart';
import '../../core/utils/date_x.dart';
import '../../data/models/appointment.dart';
import '../../data/models/doctor.dart';
import '../../data/repositories/appointment_repository.dart';
import '../../data/repositories/doctor_repository.dart';

/// Which slice of the day's bookings a view is asking for.
enum AppointmentFilter { all, active, completed, cancelled }

extension AppointmentFilterX on AppointmentFilter {
  String get label {
    switch (this) {
      case AppointmentFilter.all:
        return 'All';
      case AppointmentFilter.active:
        return 'Expected';
      case AppointmentFilter.completed:
        return 'Done';
      case AppointmentFilter.cancelled:
        return 'Cancelled';
    }
  }

  bool matches(Appointment a) {
    switch (this) {
      case AppointmentFilter.all:
        return true;
      case AppointmentFilter.active:
        return a.status.isActive;
      case AppointmentFilter.completed:
        return a.status == AppointmentStatus.completed;
      case AppointmentFilter.cancelled:
        // No-shows and reschedules sit here too: from the desk's point of view
        // they are all "did not happen as booked", and giving each its own tab
        // would leave three nearly-empty lists.
        return a.status == AppointmentStatus.cancelled ||
            a.status == AppointmentStatus.noShow ||
            a.status == AppointmentStatus.rescheduled;
    }
  }
}

class AppointmentController extends ChangeNotifier {
  AppointmentController({
    required this.context,
    AppointmentRepository? repository,
    DoctorRepository doctors = const DoctorRepository(),
  }) : _repo = repository ?? const AppointmentRepository(),
       _doctorRepo = doctors,
       _selectedDay = startOfDay(DateTime.now());

  final AuthContext context;
  final AppointmentRepository _repo;
  final DoctorRepository _doctorRepo;

  StreamSubscription<List<Appointment>>? _sub;

  DateTime _selectedDay;
  DateTime get selectedDay => _selectedDay;

  List<Appointment> _all = const [];
  bool _isLoading = true;
  Object? _error;

  List<Doctor> _doctors = const [];
  String? _doctorFilterId;
  AppointmentFilter _filter = AppointmentFilter.all;
  String _search = '';

  bool get isLoading => _isLoading;
  Object? get error => _error;
  List<Doctor> get doctors => _doctors;
  List<Doctor> get activeDoctors =>
      _doctors.where((d) => d.active).toList(growable: false);
  String? get doctorFilterId => _doctorFilterId;
  AppointmentFilter get filter => _filter;
  String get search => _search;

  /// Everything on the selected day, unfiltered. The counts on the filter chips
  /// come from here so they do not change as the user types in the search box.
  List<Appointment> get dayAppointments => _all;

  /// The list a view should render: doctor filter, then status filter, then the
  /// free-text search.
  List<Appointment> get visible {
    final doctorId = _doctorFilterId;
    final query = _search.trim().toLowerCase();
    return _all.where((a) {
      if (doctorId != null && a.doctorId != doctorId) return false;
      if (!_filter.matches(a)) return false;
      if (query.isEmpty) return true;
      // Phone is matched on digits so '98765 43210' finds '+91 9876543210'.
      return a.patientName.toLowerCase().contains(query) ||
          a.patientPhone.replaceAll(RegExp(r'\D'), '').contains(
            query.replaceAll(RegExp(r'\D'), ''),
          ) ||
          a.appointmentNumber.toLowerCase().contains(query) ||
          a.caseDescription.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  int countFor(AppointmentFilter filter) {
    final doctorId = _doctorFilterId;
    return _all
        .where(
          (a) =>
              (doctorId == null || a.doctorId == doctorId) && filter.matches(a),
        )
        .length;
  }

  /// Patients who are in the building right now.
  int get inBuilding =>
      _all.where((a) => a.status.occupiesQueue).length;

  /// Bookings whose slot has passed while still expecting the patient. The
  /// front desk's actual to-do list.
  List<Appointment> get overdue =>
      _all.where((a) => a.isOverdue).toList(growable: false);

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  Future<void> start() async {
    await _loadDoctors();
    _subscribe();
  }

  Future<void> _loadDoctors() async {
    try {
      final list = await _doctorRepo.readAll(context);
      _doctors = list;
      // A filter pointing at a doctor who has since been deactivated would show
      // an empty list with no explanation, so it is dropped.
      if (_doctorFilterId != null &&
          !list.any((d) => d.id == _doctorFilterId && d.active)) {
        _doctorFilterId = null;
      }
      notifyListeners();
    } catch (_) {
      // Non-fatal: the book still renders, just without the per-doctor filter.
      // Surfacing this as a full-screen error would block the day's work over a
      // convenience feature.
    }
  }

  void _subscribe() {
    _sub?.cancel();
    _isLoading = true;
    _error = null;
    notifyListeners();

    _sub = _repo.watchDay(context, _selectedDay).listen(
      (list) {
        _all = list;
        _isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object e) {
        _error = e;
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  void retry() => _subscribe();

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  // ── Filters ───────────────────────────────────────────────────────────────

  void selectDay(DateTime day) {
    final normalised = startOfDay(day);
    if (isSameDay(normalised, _selectedDay)) return;
    _selectedDay = normalised;
    _subscribe();
  }

  void goToToday() => selectDay(DateTime.now());

  void shiftDay(int days) =>
      selectDay(_selectedDay.add(Duration(days: days)));

  void setDoctorFilter(String? doctorId) {
    if (_doctorFilterId == doctorId) return;
    _doctorFilterId = doctorId;
    notifyListeners();
  }

  void setFilter(AppointmentFilter filter) {
    if (_filter == filter) return;
    _filter = filter;
    notifyListeners();
  }

  void setSearch(String value) {
    if (_search == value) return;
    _search = value;
    notifyListeners();
  }

  // ── Actions ───────────────────────────────────────────────────────────────
  //
  // Each returns normally on success and throws an AppFailure the caller shows.
  // The live subscription delivers the new state, so none of these mutate `_all`
  // by hand — doing so would briefly disagree with the database and then snap.

  Future<Appointment> book(AppointmentDraft draft) {
    return _repo.create(context, draft, doctor: doctorById(draft.doctorId));
  }

  Future<void> updateDetails(
    Appointment appointment, {
    String? patientName,
    String? patientPhone,
    int? patientAge,
    String? caseDescription,
    String? caseType,
    String? notes,
  }) {
    return _repo.updateDetails(
      context,
      appointment,
      patientName: patientName,
      patientPhone: patientPhone,
      patientAge: patientAge,
      caseDescription: caseDescription,
      caseType: caseType,
      notes: notes,
    );
  }

  Future<void> reschedule(
    Appointment appointment, {
    required DateTime scheduledAt,
    String? doctorId,
  }) {
    final doctor = doctorById(doctorId ?? appointment.doctorId);
    return _repo.reschedule(
      context,
      appointment,
      scheduledAt: scheduledAt,
      doctorId: doctorId,
      doctorName: doctor?.displayName,
      durationMinutes: doctor?.consultationMinutes,
    );
  }

  Future<void> cancel(Appointment appointment, {String reason = ''}) =>
      _repo.cancel(context, appointment, reason: reason);

  /// Takes a patient-requested or waitlisted booking and gives it the slot.
  Future<void> accept(Appointment appointment) =>
      _repo.accept(context, appointment);

  Future<void> confirm(Appointment appointment) =>
      _repo.markConfirmed(context, appointment);

  /// Returns the checked-in booking, which carries the token that was just
  /// allocated. The caller needs it: the number has to be read out to the
  /// patient at the desk, and the live subscription is too late for that.
  Future<Appointment> checkIn(Appointment appointment) =>
      _repo.checkIn(context, appointment);

  Future<void> markNoShow(Appointment appointment) =>
      _repo.markNoShow(context, appointment);

  Future<void> startConsultation(Appointment appointment) =>
      _repo.startConsultation(context, appointment);

  Future<void> completeConsultation(
    Appointment appointment, {
    String? recordId,
  }) => _repo.completeConsultation(context, appointment, recordId: recordId);

  Future<List<Appointment>> patientHistory(String patientId) =>
      _repo.readPatientHistory(context, patientId);

  Future<List<Appointment>> upcoming({int days = 30}) =>
      _repo.readUpcoming(context, days: days);

  Doctor? doctorById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final d in _doctors) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// The doctor to preselect when booking.
  ///
  /// Mirrors `DoctorRepository.resolveDefaultDoctorId` but answers from the
  /// already-loaded list instead of issuing a read, because the booking sheet
  /// opens on a tap and a round trip is visible.
  String? get defaultDoctorId {
    if (context.doctorId != null && context.doctorId!.isNotEmpty) {
      return context.doctorId;
    }
    final active = activeDoctors;
    return active.length == 1 ? active.first.id : null;
  }

  /// Free slot starts for [doctor] on [day], given [against] as the bookings
  /// already on that day.
  ///
  /// A slot is taken when a booking that [AppointmentStatusX.occupiesSlot]
  /// overlaps it — which is deliberately not the same as "is not terminal": a
  /// completed consultation still holds the time it used, and a waitlisted
  /// patient holds nothing.
  ///
  /// [excludeId] drops one booking from the comparison — the one being edited,
  /// which would otherwise block the slot it already occupies and so could never
  /// be left where it is.
  static List<DateTime> slotsFrom(
    Doctor doctor,
    DateTime day,
    List<Appointment> against, {
    String? excludeId,
  }) {
    final all = doctor.workingHours.slotsOn(day, doctor.consultationDuration);
    if (all.isEmpty) return const [];

    final taken = against.where(
      (a) =>
          a.doctorId == doctor.id &&
          a.status.occupiesSlot &&
          a.id != excludeId,
    );

    return all.where((slot) {
      final slotEnd = slot.add(doctor.consultationDuration);
      for (final a in taken) {
        if (slot.isBefore(a.scheduledEnd) && a.scheduledAt.isBefore(slotEnd)) {
          return false;
        }
      }
      return true;
    }).toList(growable: false);
  }

  /// [slotsFrom] against the day currently loaded.
  List<DateTime> freeSlots(Doctor doctor, DateTime day, {String? excludeId}) =>
      slotsFrom(doctor, day, _all, excludeId: excludeId);

  /// Free slots on any day, loading it first when it is not the one on screen.
  ///
  /// The booking sheet lets someone pick a date other than the one the book is
  /// showing, and answering that from `_all` would offer slots that are already
  /// taken on the day they actually chose.
  Future<List<DateTime>> availableSlots(
    Doctor doctor,
    DateTime day, {
    String? excludeId,
  }) async {
    if (isSameDay(day, _selectedDay)) {
      return freeSlots(doctor, day, excludeId: excludeId);
    }
    final onThatDay = await _repo.readDay(context, day);
    return slotsFrom(doctor, day, onThatDay, excludeId: excludeId);
  }

  /// Thrown-message helper so views do not each re-derive it.
  static String messageOf(Object error) =>
      error is AppFailure ? error.message : 'Something went wrong.';
}
