// lib/features/clinic/staff_accounts_tab.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Named staff accounts.
//
//  WHY THIS SCREEN EXISTS AT ALL:
//    The shipped app has two shared PINs per clinic. That means the audit trail
//    can only ever say "a receptionist did this", and a leaver can only be
//    locked out by changing the PIN for everyone at the front desk. This screen
//    is how a clinic gets off that, one person at a time, without a migration.
//
//  IT NAMES THE LEGACY STATE RATHER THAN HIDING IT:
//    A session that came from a shared device PIN says so at the top, with the
//    reason it matters. An account still on the old shared-salt hash is flagged
//    on its own card. Both are fixable from here, and neither is urgent enough
//    to block the clinic from working today.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/rbac/permission.dart';
import '../../core/rbac/staff_role.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models/clinic_user.dart';
import '../../data/repositories/staff_repository.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/failure_view.dart';
import 'staff_editor_sheet.dart';

class StaffAccountsTab extends StatefulWidget {
  const StaffAccountsTab({super.key, required this.session});

  final Session session;

  @override
  State<StaffAccountsTab> createState() => _StaffAccountsTabState();
}

class _StaffAccountsTabState extends State<StaffAccountsTab> {
  static const StaffRepository _repo = StaffRepository();

  List<ClinicUser> _users = const [];
  Object? _error;
  bool _isLoading = true;

  bool get _canManage => widget.session.can(Permission.staffManage);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final users = await _repo.readAll(widget.session.requireContext());
      if (!mounted) return;
      setState(() {
        _users = users;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  Future<void> _openEditor({ClinicUser? existing}) async {
    final saved = await showStaffEditor(
      context,
      session: widget.session,
      existing: existing,
    );
    if (saved != true) return;
    await _load();
    // The signed-in user may have just edited themselves. Re-reading the
    // session from the saved list makes a role change take effect now rather
    // than at the next sign-in.
    final self = widget.session.user;
    if (self == null || !mounted) return;
    for (final u in _users) {
      if (u.id == self.id) {
        widget.session.refreshUser(u);
        break;
      }
    }
  }

  Future<void> _toggleActive(ClinicUser user) async {
    final reactivating = !user.active;
    if (!reactivating) {
      final confirmed = await _confirmDeactivate(user);
      if (confirmed != true) return;
    }
    try {
      await _repo.setActive(
        widget.session.requireContext(),
        user.id,
        reactivating,
      );
      if (!mounted) return;
      showSuccess(
        context,
        reactivating
            ? '${user.name} can sign in again.'
            : '${user.name} can no longer sign in.',
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showFailure(context, e);
    }
  }

  Future<bool?> _confirmDeactivate(ClinicUser user) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Revoke access for ${user.name}?'),
        content: const Text(
          'They will not be able to sign in from any device, starting '
          'immediately.\n\n'
          'Nothing is deleted. Their name stays on every prescription, report '
          'and record they created, and you can restore access at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Revoke access'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return FailureView(error: _error!, onRetry: _load);

    final selfId = widget.session.context?.userId;

    final body = _users.isEmpty
        ? ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              if (widget.session.isLegacyDeviceSession)
                const _SharedPinNotice(),
              EmptyState(
                icon: Icons.group_outlined,
                title: 'No staff accounts yet',
                message:
                    'Right now everyone at this clinic shares the same two '
                    'PINs, so records show which role did something but never '
                    'who.\n\n'
                    'Give each person their own account and that changes — and '
                    'when someone leaves you revoke one login instead of '
                    'changing the PIN for the whole front desk.',
                actionLabel: _canManage ? 'Add the first account' : null,
                onAction: _canManage ? () => _openEditor() : null,
              ),
            ],
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                96,
              ),
              children: [
                if (widget.session.isLegacyDeviceSession)
                  const _SharedPinNotice(),
                for (final user in _users)
                  _StaffCard(
                    user: user,
                    isSelf: user.id == selfId,
                    canManage: _canManage,
                    onEdit: () => _openEditor(existing: user),
                    onToggleActive: () => _toggleActive(user),
                  ),
              ],
            ),
          );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: body,
      floatingActionButton: _canManage && _users.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add account'),
            )
          : null,
    );
  }
}

/// Shown when the current session came from a shared device PIN.
class _SharedPinNotice extends StatelessWidget {
  const _SharedPinNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.groups_outlined, size: 18, color: AppColors.warning),
          SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You are signed in with a shared PIN',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: AppSpacing.xs),
                Text(
                  'Everything done on this device is recorded against the role, '
                  'not against a person. Adding accounts below fixes that. The '
                  'shared PINs keep working either way.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.textPrimary,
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

class _StaffCard extends StatelessWidget {
  const _StaffCard({
    required this.user,
    required this.isSelf,
    required this.canManage,
    required this.onEdit,
    required this.onToggleActive,
  });

  final ClinicUser user;
  final bool isSelf;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final muted = !user.active;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: muted
                      ? AppColors.upcomingLight
                      : user.role.color.withValues(alpha: 0.14),
                  child: Icon(
                    user.role.icon,
                    size: 20,
                    color: muted ? AppColors.upcoming : user.role.color,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: muted
                                    ? AppColors.textSecondary
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (isSelf) ...[
                            const SizedBox(width: AppSpacing.sm),
                            const _Tag(label: 'You'),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.role.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: muted
                              ? AppColors.textSecondary
                              : user.role.color,
                        ),
                      ),
                    ],
                  ),
                ),
                if (canManage)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, size: 20),
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
                      if (value == 'toggle') onToggleActive();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('Edit / reset PIN'),
                      ),
                      // Deactivating yourself is refused by the repository, so
                      // the option is not offered.
                      if (!isSelf)
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(
                            user.active ? 'Revoke access' : 'Restore access',
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (!user.active)
                  const _Chip(
                    icon: Icons.block,
                    label: 'Access revoked',
                    color: AppColors.upcoming,
                    background: AppColors.upcomingLight,
                  ),
                if (user.doctorId != null)
                  const _Chip(
                    icon: Icons.link,
                    label: 'Linked to a doctor profile',
                    color: AppColors.textSecondary,
                    background: AppColors.background,
                  ),
                _Chip(
                  icon: user.lastLoginAt == null
                      ? Icons.schedule_outlined
                      : Icons.login,
                  label: user.lastLoginAt == null
                      ? 'Never signed in'
                      : 'Last signed in ${_relative(user.lastLoginAt!)}',
                  color: AppColors.textSecondary,
                  background: AppColors.background,
                ),
              ],
            ),
            if (!user.hasPin) ...[
              const SizedBox(height: AppSpacing.md),
              const _CardNotice(
                icon: Icons.key_off_outlined,
                color: AppColors.error,
                background: AppColors.errorLight,
                text:
                    'No PIN set, so this person cannot sign in yet. Use '
                    'Edit / reset PIN to give them one.',
              ),
            ] else if (user.needsPinUpgrade) ...[
              const SizedBox(height: AppSpacing.md),
              const _CardNotice(
                icon: Icons.upgrade,
                color: AppColors.warning,
                background: AppColors.warningLight,
                text:
                    'This PIN is still stored the old way. It upgrades itself '
                    'the next time they sign in — nothing to do.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _relative(DateTime when) {
    final delta = DateTime.now().difference(when);
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes}m ago';
    if (delta.inHours < 24) return '${delta.inHours}h ago';
    if (delta.inDays < 30) return '${delta.inDays}d ago';
    return '${when.day.toString().padLeft(2, '0')}/'
        '${when.month.toString().padLeft(2, '0')}/${when.year}';
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _CardNotice extends StatelessWidget {
  const _CardNotice({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                height: 1.35,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
