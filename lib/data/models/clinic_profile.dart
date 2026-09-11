// lib/data/models/clinic_profile.dart
// ─────────────────────────────────────────────────────────────────────────────
//  A clinic's own identity: what appears on a prescription header, in a
//  WhatsApp message and on a public tracking page.
//
//  The shipped app has no such record — the clinic code is the only thing it
//  knows about a tenant, and the prescription PDF carries no clinic branding at
//  all. Everything here is clinic-owned configuration, never patient data.
//
//  PUBLIC EXPOSURE:
//    [toPublicJson] is the ONLY shape that may be copied to an unauthenticated
//    surface (the queue tracking page). It deliberately omits the contact email
//    and any internal fields, because that page is readable by anyone holding a
//    link. See security finding S8.
// ─────────────────────────────────────────────────────────────────────────────

class ClinicProfile {
  const ClinicProfile({
    required this.clinicId,
    required this.name,
    this.tagline = '',
    this.addressLine1 = '',
    this.addressLine2 = '',
    this.city = '',
    this.state = '',
    this.postalCode = '',
    this.phone = '',
    this.email = '',
    this.website = '',
    this.logoUrl = '',
    this.registrationNumber = '',
    this.active = true,
    this.createdAt,
  });

  final String clinicId;
  final String name;
  final String tagline;

  final String addressLine1;
  final String addressLine2;
  final String city;
  final String state;
  final String postalCode;

  final String phone;
  final String email;
  final String website;

  /// Firebase Storage URL for the letterhead logo used by the prescription PDF.
  final String logoUrl;

  /// The clinic's own registration/licence number, printed on prescriptions.
  /// Distinct from a doctor's medical-council registration number.
  final String registrationNumber;

  /// A deactivated clinic keeps its data but can no longer be signed into.
  /// Used by the super admin when a subscription lapses — never a delete.
  final bool active;

  final DateTime? createdAt;

  /// Address as it should appear on a prescription letterhead, skipping the
  /// parts a clinic left blank rather than printing stray commas.
  String get formattedAddress => [
    addressLine1,
    addressLine2,
    [city, state].where((p) => p.isNotEmpty).join(', '),
    postalCode,
  ].where((p) => p.trim().isNotEmpty).join('\n');

  bool get isConfigured => name.trim().isNotEmpty;

  ClinicProfile copyWith({
    String? name,
    String? tagline,
    String? addressLine1,
    String? addressLine2,
    String? city,
    String? state,
    String? postalCode,
    String? phone,
    String? email,
    String? website,
    String? logoUrl,
    String? registrationNumber,
    bool? active,
  }) {
    return ClinicProfile(
      clinicId: clinicId,
      name: name ?? this.name,
      tagline: tagline ?? this.tagline,
      addressLine1: addressLine1 ?? this.addressLine1,
      addressLine2: addressLine2 ?? this.addressLine2,
      city: city ?? this.city,
      state: state ?? this.state,
      postalCode: postalCode ?? this.postalCode,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      website: website ?? this.website,
      logoUrl: logoUrl ?? this.logoUrl,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      active: active ?? this.active,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'tagline': tagline,
    'addressLine1': addressLine1,
    'addressLine2': addressLine2,
    'city': city,
    'state': state,
    'postalCode': postalCode,
    'phone': phone,
    'email': email,
    'website': website,
    'logoUrl': logoUrl,
    'registrationNumber': registrationNumber,
    'active': active,
    'createdAt': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
  };

  /// The subset safe to publish on an unauthenticated page.
  ///
  /// A patient waiting in the queue needs to know which clinic they are looking
  /// at and how to phone it. They do not need the clinic's admin email, licence
  /// number or website analytics, so those stay out. Adding a field here is a
  /// deliberate decision to make it world-readable.
  Map<String, dynamic> toPublicJson() => {
    'name': name,
    'logoUrl': logoUrl,
    'phone': phone,
    'city': city,
  };

  factory ClinicProfile.fromJson(
    Map<String, dynamic> json, {
    required String clinicId,
  }) {
    return ClinicProfile(
      clinicId: clinicId,
      name: json['name'] as String? ?? '',
      tagline: json['tagline'] as String? ?? '',
      addressLine1: json['addressLine1'] as String? ?? '',
      addressLine2: json['addressLine2'] as String? ?? '',
      city: json['city'] as String? ?? '',
      state: json['state'] as String? ?? '',
      postalCode: json['postalCode'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      website: json['website'] as String? ?? '',
      logoUrl: json['logoUrl'] as String? ?? '',
      registrationNumber: json['registrationNumber'] as String? ?? '',
      active: json['active'] as bool? ?? true,
      createdAt: _epoch(json['createdAt']),
    );
  }

  /// A clinic that exists in the database but has never opened the settings
  /// screen. Lets every caller assume a non-null profile.
  factory ClinicProfile.empty(String clinicId) =>
      ClinicProfile(clinicId: clinicId, name: '');

  static DateTime? _epoch(dynamic v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) return DateTime.tryParse(v);
    return null;
  }
}
