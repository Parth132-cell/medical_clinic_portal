// lib/core/errors/app_failure.dart
// ─────────────────────────────────────────────────────────────────────────────
//  A single, typed failure representation.
//
//  Existing code either rethrows raw exceptions or swallows them into
//  `debugPrint`. Repositories added from here on wrap their errors in an
//  AppFailure so the UI can show something meaningful instead of a stack trace.
// ─────────────────────────────────────────────────────────────────────────────

enum FailureKind {
  network,
  permission,
  notFound,
  conflict,
  validation,
  configuration,
  unknown,
}

class AppFailure implements Exception {
  const AppFailure(this.kind, this.message, {this.cause, this.stackTrace});

  final FailureKind kind;

  /// Safe to display to an end user. Must never contain patient data,
  /// credentials or raw backend payloads.
  final String message;

  final Object? cause;
  final StackTrace? stackTrace;

  const AppFailure.network(String message, {Object? cause})
    : this(FailureKind.network, message, cause: cause);

  const AppFailure.permission(String message)
    : this(FailureKind.permission, message);

  const AppFailure.notFound(String message)
    : this(FailureKind.notFound, message);

  const AppFailure.conflict(String message)
    : this(FailureKind.conflict, message);

  const AppFailure.validation(String message)
    : this(FailureKind.validation, message);

  const AppFailure.configuration(String message)
    : this(FailureKind.configuration, message);

  @override
  String toString() => 'AppFailure(${kind.name}): $message';
}
