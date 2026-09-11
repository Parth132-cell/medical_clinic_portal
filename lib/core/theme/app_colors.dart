// lib/core/theme/app_colors.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Single source of truth for every colour token in the app.
//
//  Moved verbatim out of main.dart during the architecture refactor so that
//  feature code never has to import the app entry point. The values are
//  unchanged — every existing screen renders exactly as before.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';

class AppColors {
  const AppColors._();

  static const Color primary = Color(0xFF2D5BFF);
  static const Color primaryLight = Color(0xFFF0F4FF);
  static const Color secondary = Color(0xFF1DD1A1);
  static const Color secondaryLight = Color(0xFFE8F8F5);
  static const Color warning = Color(0xFFFF6B35);
  static const Color warningLight = Color(0xFFFFF5F0);
  static const Color success = Color(0xFF00B894);
  static const Color successLight = Color(0xFFE8F8F5);
  static const Color error = Color(0xFFE74C3C);
  static const Color errorLight = Color(0xFFFDEDED);
  static const Color background = Color(0xFFF8F9FF);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color textPrimary = Color(0xFF1F2937);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color overdue = Color(0xFFE74C3C);
  static const Color overdueLight = Color(0xFFFDEDED);
  static const Color today = Color(0xFF00B894);
  static const Color todayLight = Color(0xFFE8F8F5);
  static const Color upcoming = Color(0xFF95A5A6);
  static const Color upcomingLight = Color(0xFFF5F6FA);

  // ── Queue / appointment status palette (added for the Smart Patient Flow
  //    feature set; nothing existing depends on these). ────────────────────
  static const Color waiting = Color(0xFF95A5A6);
  static const Color waitingLight = Color(0xFFF5F6FA);
  static const Color notified = Color(0xFF0984E3);
  static const Color notifiedLight = Color(0xFFEAF3FE);
  static const Color ready = Color(0xFF6C5CE7);
  static const Color readyLight = Color(0xFFF0EEFC);
  static const Color inConsultation = Color(0xFF00B894);
  static const Color inConsultationLight = Color(0xFFE8F8F5);
  static const Color skipped = Color(0xFFFDCB6E);
  static const Color skippedLight = Color(0xFFFFF8E7);
  static const Color noShow = Color(0xFFE17055);
  static const Color noShowLight = Color(0xFFFDF0EC);
}
