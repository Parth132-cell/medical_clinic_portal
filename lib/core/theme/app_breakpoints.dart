// lib/core/theme/app_breakpoints.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Responsive breakpoints.
//
//  The existing screens hardcode `MediaQuery.of(context).size.width < 700`
//  (portals) and `< 600` (medicine rows). Those exact numbers are preserved
//  here so extracting the widgets does not change any layout behaviour.
// ─────────────────────────────────────────────────────────────────────────────

import 'package:flutter/widgets.dart';

class AppBreakpoints {
  const AppBreakpoints._();

  /// Below this width the portals switch from a two-pane layout to a
  /// single-pane list/detail flow.
  static const double pane = 700;

  /// Below this width form rows stack vertically instead of sitting side by
  /// side.
  static const double formRow = 600;

  /// Tablet / desktop threshold for the public tracking page.
  static const double wide = 1000;

  static bool isNarrow(BuildContext context) =>
      MediaQuery.sizeOf(context).width < pane;

  static bool isFormNarrow(BuildContext context) =>
      MediaQuery.sizeOf(context).width < formRow;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wide;
}
