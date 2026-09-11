// lib/shared/widgets/connection_error_screen.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Shown when the clinic database cannot be reached.
//
//  Extracted verbatim from the original 4,100-line main.dart. Behaviour is
//  unchanged; only the file boundary is new.
// ─────────────────────────────────────────────────────────────────────────────


import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CONNECTION ERROR SCREEN
// ─────────────────────────────────────────────────────────────────────────────
// ClinicController already set `error` on a Firebase failure or its 10-second
// timeout, but no widget read it — so the portal simply rendered empty. This
// gives the failure a face and a retry button.
// ─────────────────────────────────────────────────────────────────────────────
class ConnectionErrorScreen extends StatelessWidget {
  const ConnectionErrorScreen({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 56,
                  color: AppColors.warning,
                ),
                const SizedBox(height: 20),
                Text(
                  'Cannot reach the clinic database',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
