// lib/core/config/app_config.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Compile-time configuration.
//
//  SECURITY CONTRACT — read before adding anything here:
//
//   • NOTHING in this file may contain a real credential, key, token or secret.
//     Every value is read from `--dart-define` and defaults to EMPTY.
//   • A missing value must DISABLE the corresponding feature, never crash and
//     never fall back to a hardcoded default.
//   • AI model-vendor keys are deliberately absent. The Flutter app only ever
//     learns a backend URL (`AI_BACKEND_URL`); the vendor key lives on that
//     backend. See docs/03_SECURITY.md.
//   • Anything passed via `--dart-define` is embedded in the compiled binary
//     and is therefore readable by a determined user. Use it for endpoints and
//     public identifiers only — never for a secret that grants write access.
//
//  Example build:
//    flutter build web \
//      --dart-define=AI_BACKEND_URL=https://api.example.com/ai \
//      --dart-define=WHATSAPP_PHONE_NUMBER_ID=123456789 \
//      --dart-define=PUBLIC_BASE_URL=https://clinic.example.com
// ─────────────────────────────────────────────────────────────────────────────

class AppConfig {
  const AppConfig._();

  // ── Public web origin, used to build patient-facing tracking links ────────
  static const String publicBaseUrl = String.fromEnvironment(
    'PUBLIC_BASE_URL',
    defaultValue: '',
  );

  // ── WhatsApp Cloud API ────────────────────────────────────────────────────
  // The access token is intentionally NOT read here. Sending through the Cloud
  // API requires a bearer token that must never ship inside the client, so the
  // Cloud provider routes through `notificationBackendUrl`. When that backend
  // is not configured the app silently falls back to the existing wa.me deep
  // link, which is exactly today's behaviour.
  static const String whatsAppPhoneNumberId = String.fromEnvironment(
    'WHATSAPP_PHONE_NUMBER_ID',
    defaultValue: '',
  );

  /// Server that holds the WhatsApp / SMS / email credentials and performs the
  /// actual send. Empty ⇒ only the deep-link provider is available.
  static const String notificationBackendUrl = String.fromEnvironment(
    'NOTIFICATION_BACKEND_URL',
    defaultValue: '',
  );

  // ── AI assistant (Phase 3) ────────────────────────────────────────────────
  /// URL of the customer's own AI proxy. The model-vendor API key lives there,
  /// never here.
  static const String aiBackendUrl = String.fromEnvironment(
    'AI_BACKEND_URL',
    defaultValue: '',
  );

  // ── Locale / dialing ──────────────────────────────────────────────────────
  /// Default country calling code, used when a stored phone number has no
  /// prefix. Overridable per deployment; defaults to India to match the
  /// existing hardcoded '91' behaviour.
  static const String defaultCountryCode = String.fromEnvironment(
    'DEFAULT_COUNTRY_CODE',
    defaultValue: '91',
  );

  // ── Derived feature flags ─────────────────────────────────────────────────
  static bool get hasNotificationBackend => notificationBackendUrl.isNotEmpty;
  static bool get hasWhatsAppCloud =>
      hasNotificationBackend && whatsAppPhoneNumberId.isNotEmpty;
  static bool get hasAiBackend => aiBackendUrl.isNotEmpty;
  static bool get hasPublicBaseUrl => publicBaseUrl.isNotEmpty;

  /// Human-readable summary for the in-app diagnostics screen. Deliberately
  /// reports only whether each value is configured — never the value itself.
  static Map<String, bool> get configuredFeatures => {
    'Public tracking links': hasPublicBaseUrl,
    'Notification backend': hasNotificationBackend,
    'WhatsApp Cloud API': hasWhatsAppCloud,
    'AI assistant': hasAiBackend,
  };
}
