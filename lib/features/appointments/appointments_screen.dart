// lib/features/appointments/appointments_screen.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The appointment book.
//
//  A DAY AT A TIME, BECAUSE THAT IS THE UNIT OF WORK:
//    A front desk works today. The book is potentially years long, so the screen
//    holds one day and moves between them — which is also what keeps the live
//    subscription to a few dozen rows instead of the whole history.
//
//  THE SECOND TAB IS "UPCOMING", NOT "ALL":
//    The other real question at a desk is "what is coming", and it spans days.
//    That view is a one-shot read rather than a subscription: it is consulted,
//    not watched, and a live listener over thirty days of bookings would cost
//    far more than it is worth.
//
//  ACTIONS ARE CONFIRMED WHEN THEY LOSE SOMETHING:
//    Check-in and start are one tap — they are reversible and constant. Cancel
//    and no-show ask first, because both are terminal: the status machine has no
//    path back out of either, by design.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/session.dart';
import '../../core/errors/app_failure.dart';
import '../../core/rbac/permission.dart';
import '../../core/theme/app_breakpoints.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_x.dart';
import '../../core/utils/phone_x.dart';
import '../../data/models/appointment.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/failure_view.dart';
import 'appointment_controller.dart';
import 'appointment_editor_sheet.dart';
import 'widgets/appointment_card.dart';

/// Pushes the appointment book.
Future<void> openAppointments(BuildContext context, Session session) {
  return Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => AppointmentsScreen(session: session)),
  );
}

class AppointmentsScreen extends StatefulWidget {
  const AppointmentsScreen({super.key, required this.session});

  final Session session;

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> {
  static const AppFailure _denied = AppFailure.permission(
    'Your role does not include the appointment book.',
  );

  AppointmentController? _controller;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.session.can(Permission.appointmentView)) {
      final controller = AppointmentController(
        context: widget.session.requireContext(),
      );
      _controller = controller;
      controller.start();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Appointments')),
        body: const FailureView(error: _denied),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Appointments'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.today_outlined, size: 20), text: 'Day'),
              Tab(
                icon: Icon(Icons.upcoming_outlined, size: 20),
                text: 'Upcoming',
              ),
            ],
          ),
        ),
        floatingActionButton: widget.session.can(Permission.appointmentCreate)
            ? FloatingActionButton.extended(
                onPressed: () => _book(controller),
                icon: const Icon(Icons.add),
                label: const Text('Book'),
              )
            : null,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) => TabBarView(
                  children: [
                    _DayTab(
                      controller: controller,
                      session: widget.session,
                      searchController: _searchController,
                      onAction: _handle,
                      onBook: () => _book(controller),
                    ),
                    _UpcomingTab(
                      controller: controller,
                      session: widget.session,
                      onAction: _handle,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _book(AppointmentController controller) async {
    final saved = await showAppointmentEditor(
      context,
      controller: controller,
      initialDay: controller.selectedDay,
    );
    if (saved == true && mounted) {
      showSuccess(context, 'Appointment booked.');
    }
  }

  /// One entry point for every card action, so the day list and the upcoming
  /// list cannot drift in what a given button does.
  Future<void> _handle(
    AppointmentAction action,
    Appointment appointment,
  ) async {
    final controller = _controller;
    if (controller == null) return;

    try {
      switch (action) {
        case AppointmentAction.edit:
          final saved = await showAppointmentEditor(
            context,
            controller: controller,
            existing: appointment,
          );
          if (saved == true && mounted) {
            showSuccess(context, 'Appointment updated.');
          }
          return;

        case AppointmentAction.history:
          await _showHistory(controller, appointment);
          return;

        case AppointmentAction.call:
          await _call(appointment);
          return;

        case AppointmentAction.accept:
          await controller.accept(appointment);
          _say('Appointment accepted.');
          return;

        case AppointmentAction.confirm:
          await controller.confirm(appointment);
          _say('Marked as confirmed with the patient.');
          return;

        case AppointmentAction.checkIn:
          final checkedIn = await controller.checkIn(appointment);
          _say(
            checkedIn.appointmentNumber.isEmpty
                ? 'Checked in. No token could be issued — the counter was '
                      'unreachable.'
                : 'Checked in. Token ${checkedIn.appointmentNumber}.',
          );
          return;

        case AppointmentAction.startConsultation:
          await controller.startConsultation(appointment);
          _say('Consultation started.');
          return;

        case AppointmentAction.completeConsultation:
          await controller.completeConsultation(appointment);
          _say('Consultation completed.');
          return;

        case AppointmentAction.noShow:
          final ok = await _confirm(
            title: 'Mark as no-show?',
            message:
                '${appointment.patientName} will be recorded as not having '
                'attended. This cannot be undone — rebook them instead if they '
                'turn up later.',
            confirmLabel: 'Mark no-show',
          );
          if (ok != true) return;
          await controller.markNoShow(appointment);
          _say('Marked as a no-show.');
          return;

        case AppointmentAction.cancel:
          final reason = await _askCancelReason(appointment);
          if (reason == null) return;
          await controller.cancel(appointment, reason: reason);
          _say('Appointment cancelled.');
          return;
      }
    } catch (e) {
      if (!mounted) return;
      showFailure(context, e);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    showSuccess(context, message);
  }

  Future<void> _call(Appointment appointment) async {
    final number = toDialingNumber(appointment.patientPhone);
    if (number == null) {
      if (mounted) {
        showFailure(
          context,
          const AppFailure.validation(
            'That patient has no dialable phone number on the booking.',
          ),
        );
      }
      return;
    }
    final uri = Uri.parse('tel:$number');
    if (!await launchUrl(uri) && mounted) {
      showFailure(
        context,
        const AppFailure(FailureKind.unknown, 'Could not open the dialer.'),
      );
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  /// Returns the reason, or null when the dialog was dismissed.
  ///
  /// The reason is optional but asked for every time: six months later, "why did
  /// this patient cancel" is a question with no other source.
  Future<String?> _askCancelReason(Appointment appointment) {
    return showDialog<String>(
      context: context,
      builder: (_) => _CancelReasonDialog(appointment: appointment),
    );
  }

  Future<void> _showHistory(
    AppointmentController controller,
    Appointment appointment,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PatientHistorySheet(
        controller: controller,
        appointment: appointment,
      ),
    );
  }
}

// ── Cancel dialog ────────────────────────────────────────────────────────────

/// A StatefulWidget rather than an inline AlertDialog so the TextEditingController
/// is disposed by the framework. Disposing it when the future completes instead
/// would tear it down while the dialog is still animating out, with the field
/// still attached to it.
class _CancelReasonDialog extends StatefulWidget {
  const _CancelReasonDialog({required this.appointment});

  final Appointment appointment;

  @override
  State<_CancelReasonDialog> createState() => _CancelReasonDialogState();
}

class _CancelReasonDialogState extends State<_CancelReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    return AlertDialog(
      title: const Text('Cancel this appointment?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${a.patientName} · ${a.timeLabel}, ${a.dateLabel}',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _reason,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'Patient called to postpone',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _reason.text.trim()),
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          child: const Text('Cancel appointment'),
        ),
      ],
    );
  }
}

// ── Day tab ──────────────────────────────────────────────────────────────────

class _DayTab extends StatelessWidget {
  const _DayTab({
    required this.controller,
    required this.session,
    required this.searchController,
    required this.onAction,
    required this.onBook,
  });

  final AppointmentController controller;
  final Session session;
  final TextEditingController searchController;
  final Future<void> Function(AppointmentAction, Appointment) onAction;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    final visible = controller.visible;
    return Column(
      children: [
        _DayHeader(controller: controller),
        _Toolbar(controller: controller, searchController: searchController),
        Expanded(
          child: Builder(
            builder: (context) {
              if (controller.isLoading) {
                return const Center(child: CircularProgressIndicator());
              }
              final error = controller.error;
              if (error != null) {
                return FailureView(error: error, onRetry: controller.retry);
              }
              if (visible.isEmpty) {
                return _DayEmpty(
                  controller: controller,
                  canBook: session.can(Permission.appointmentCreate),
                  onBook: onBook,
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  96,
                ),
                itemCount: visible.length,
                itemBuilder: (_, i) => AppointmentCard(
                  appointment: visible[i],
                  context_: controller.context,
                  onAction: (action) => onAction(action, visible[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.controller});

  final AppointmentController controller;

  @override
  Widget build(BuildContext context) {
    final day = controller.selectedDay;
    final isToday = isSameDay(day, DateTime.now());
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      color: AppColors.surfaceLight,
      child: Row(
        children: [
          IconButton(
            onPressed: () => controller.shiftDay(-1),
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Previous day',
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => _pickDay(context, controller),
              child: Column(
                children: [
                  Text(
                    formatLongDate(day),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _summaryLine(controller),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: () => controller.shiftDay(1),
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Next day',
          ),
          // Only offered when it would do something, so it is never a button
          // that appears to do nothing.
          if (!isToday)
            TextButton(
              onPressed: controller.goToToday,
              child: const Text('Today'),
            ),
        ],
      ),
    );
  }

  static String _summaryLine(AppointmentController c) {
    if (c.isLoading) return 'Loading…';
    final total = c.dayAppointments.length;
    if (total == 0) return 'Nothing booked';
    final parts = <String>['$total booked'];
    if (c.inBuilding > 0) parts.add('${c.inBuilding} in the building');
    final overdue = c.overdue.length;
    if (overdue > 0) parts.add('$overdue overdue');
    return parts.join(' · ');
  }

  static Future<void> _pickDay(
    BuildContext context,
    AppointmentController controller,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: controller.selectedDay,
      firstDate: startOfDay(now).subtract(const Duration(days: 365)),
      lastDate: startOfDay(now).add(const Duration(days: 730)),
    );
    if (picked != null) controller.selectDay(picked);
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.controller, required this.searchController});

  final AppointmentController controller;
  final TextEditingController searchController;

  @override
  Widget build(BuildContext context) {
    final doctors = controller.activeDoctors;
    return Container(
      color: AppColors.surfaceLight,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: TextField(
                    controller: searchController,
                    onChanged: controller.setSearch,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Name, phone or token',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: controller.search.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                searchController.clear();
                                controller.setSearch('');
                              },
                            ),
                    ),
                  ),
                ),
              ),
              if (doctors.isNotEmpty && !AppBreakpoints.isFormNarrow(context))
                Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.md),
                  child: _DoctorFilter(controller: controller),
                ),
            ],
          ),
          if (doctors.isNotEmpty && AppBreakpoints.isFormNarrow(context))
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: SizedBox(
                width: double.infinity,
                child: _DoctorFilter(controller: controller),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final filter in AppointmentFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: ChoiceChip(
                      label: Text(
                        '${filter.label} · ${controller.countFor(filter)}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      selected: controller.filter == filter,
                      showCheckmark: false,
                      selectedColor: AppColors.primaryLight,
                      backgroundColor: AppColors.background,
                      side: BorderSide(
                        color: controller.filter == filter
                            ? AppColors.primary
                            : AppColors.border,
                      ),
                      labelStyle: TextStyle(
                        color: controller.filter == filter
                            ? AppColors.primary
                            : AppColors.textSecondary,
                        fontWeight: controller.filter == filter
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                      onSelected: (_) => controller.setFilter(filter),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DoctorFilter extends StatelessWidget {
  const _DoctorFilter({required this.controller});

  final AppointmentController controller;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String?>(
      initialValue: controller.doctorFilterId,
      isExpanded: true,
      isDense: true,
      decoration: const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
      ),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('All doctors', style: TextStyle(fontSize: 13)),
        ),
        for (final d in controller.activeDoctors)
          DropdownMenuItem<String?>(
            value: d.id,
            child: Text(
              d.displayName,
              style: const TextStyle(fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: controller.setDoctorFilter,
    );
  }
}

class _DayEmpty extends StatelessWidget {
  const _DayEmpty({
    required this.controller,
    required this.canBook,
    required this.onBook,
  });

  final AppointmentController controller;
  final bool canBook;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    // "Nothing booked" and "nothing matches your filter" are different problems
    // with different fixes, and offering "Book an appointment" for the second
    // one would be answering a question nobody asked.
    final isFiltered =
        controller.dayAppointments.isNotEmpty &&
        (controller.search.isNotEmpty ||
            controller.filter != AppointmentFilter.all ||
            controller.doctorFilterId != null);

    if (isFiltered) {
      return const EmptyState(
        icon: Icons.filter_alt_off_outlined,
        title: 'Nothing matches',
        message:
            'There are bookings on this day, but none match the current '
            'search and filters.',
      );
    }

    return EmptyState(
      icon: Icons.event_available_outlined,
      title: 'Nothing booked',
      message: isSameDay(controller.selectedDay, DateTime.now())
          ? 'No appointments today yet. Walk-ins still work from the Register '
                'tab — this book is for scheduled visits.'
          : 'No appointments on ${formatDate(controller.selectedDay)}.',
      actionLabel: canBook ? 'Book an appointment' : null,
      onAction: canBook ? onBook : null,
    );
  }
}

// ── Upcoming tab ─────────────────────────────────────────────────────────────

class _UpcomingTab extends StatefulWidget {
  const _UpcomingTab({
    required this.controller,
    required this.session,
    required this.onAction,
  });

  final AppointmentController controller;
  final Session session;
  final Future<void> Function(AppointmentAction, Appointment) onAction;

  @override
  State<_UpcomingTab> createState() => _UpcomingTabState();
}

class _UpcomingTabState extends State<_UpcomingTab>
    with AutomaticKeepAliveClientMixin {
  List<Appointment>? _appointments;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _appointments = null;
      _error = null;
    });
    try {
      final list = await widget.controller.upcoming();
      if (!mounted) return;
      setState(() => _appointments = list);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final error = _error;
    if (error != null) return FailureView(error: error, onRetry: _load);

    final list = _appointments;
    if (list == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (list.isEmpty) {
      return const EmptyState(
        icon: Icons.event_note_outlined,
        title: 'Nothing coming up',
        message: 'No appointments are booked over the next 30 days.',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          96,
        ),
        itemCount: list.length,
        itemBuilder: (_, i) => AppointmentCard(
          appointment: list[i],
          context_: widget.controller.context,
          showDate: true,
          onAction: (action) async {
            await widget.onAction(action, list[i]);
            // The upcoming list is a one-shot read, so unlike the day book it
            // does not hear about its own changes. Reloaded after any action,
            // because most of them move a booking off this list.
            if (mounted) await _load();
          },
        ),
      ),
    );
  }
}

// ── Patient history ──────────────────────────────────────────────────────────

class _PatientHistorySheet extends StatefulWidget {
  const _PatientHistorySheet({
    required this.controller,
    required this.appointment,
  });

  final AppointmentController controller;
  final Appointment appointment;

  @override
  State<_PatientHistorySheet> createState() => _PatientHistorySheetState();
}

class _PatientHistorySheetState extends State<_PatientHistorySheet> {
  List<Appointment>? _history;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.controller.patientHistory(
        widget.appointment.patientId,
      );
      if (!mounted) return;
      setState(() => _history = list);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (_, scrollController) => Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surfaceLight,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.patientName.isEmpty ? 'Patient' : a.patientName,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        a.patientPhone.isEmpty
                            ? 'No phone on file'
                            : a.patientPhone,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(child: _body(scrollController)),
        ],
      ),
    );
  }

  Widget _body(ScrollController scrollController) {
    final error = _error;
    if (error != null) return FailureView(error: error, onRetry: _load);

    final history = _history;
    if (history == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (history.isEmpty) {
      return const EmptyState(
        icon: Icons.history,
        title: 'No earlier bookings',
        message: 'This is the first appointment recorded for this patient.',
      );
    }

    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: history.length,
      itemBuilder: (_, i) => AppointmentCard(
        appointment: history[i],
        context_: widget.controller.context,
        showDate: true,
        // Read-only: this sheet is opened to answer "what happened before",
        // and offering check-in for a visit from March would be a trap.
        onAction: (_) {},
      ),
    );
  }
}
