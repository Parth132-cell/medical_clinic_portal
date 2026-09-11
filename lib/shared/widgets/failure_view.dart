// lib/shared/widgets/failure_view.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Showing an AppFailure to a user.
//
//  WHY A SHARED HELPER:
//    `AppFailure.message` is written to be safe to display — it never contains
//    patient data, credentials or a raw backend payload. Everything else does
//    not have that guarantee, so an unrecognised error is rendered as a fixed
//    generic string and the real object goes to the debug console instead. One
//    helper means no screen has to remember that rule.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

import '../../core/errors/app_failure.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

/// The safe user-facing text for [error].
String failureMessage(Object error) {
  if (error is AppFailure) return error.message;
  // Never interpolate an unknown error into the UI — it could be a Firebase
  // payload carrying a path, a key or a field value.
  debugPrint('[failureMessage] unhandled error: $error');
  return 'Something went wrong. Please try again.';
}

Color _colorFor(Object error) {
  if (error is AppFailure) {
    switch (error.kind) {
      case FailureKind.permission:
        return AppColors.error;
      case FailureKind.validation:
        return AppColors.warning;
      case FailureKind.network:
      case FailureKind.notFound:
      case FailureKind.conflict:
      case FailureKind.configuration:
      case FailureKind.unknown:
        return AppColors.textPrimary;
    }
  }
  return AppColors.textPrimary;
}

/// Shows [error] in a snack bar. Safe to call after an await — it no-ops when
/// the messenger is gone.
void showFailure(BuildContext context, Object error) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(failureMessage(error)),
        backgroundColor: _colorFor(error),
        duration: const Duration(seconds: 5),
      ),
    );
}

/// Confirmation for an action that succeeded.
void showSuccess(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.success,
        duration: const Duration(seconds: 3),
      ),
    );
}

/// Full-panel error with a retry, for when a screen has nothing else to show.
class FailureView extends StatelessWidget {
  const FailureView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final isPermission =
        error is AppFailure && (error as AppFailure).kind == FailureKind.permission;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isPermission ? Icons.lock_outline : Icons.cloud_off_outlined,
              size: 40,
              color: isPermission ? AppColors.error : AppColors.textSecondary,
            ),
            const SizedBox(height: AppSpacing.lg),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                failureMessage(error),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            // A permission failure is not retryable — the answer will not change
            // on a second attempt, and offering a retry implies it might.
            if (onRetry != null && !isPermission) ...[
              const SizedBox(height: AppSpacing.xl),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
