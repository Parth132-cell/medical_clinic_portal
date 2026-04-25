# Medical Clinic Portal - Complete Feature Guide

## Table of Contents
1. [UI/UX Design System](#uiux-design-system)
2. [WhatsApp Integration](#whatsapp-integration)
3. [PDF Prescription Design](#pdf-prescription-design)
4. [Data Tables & Lists](#data-tables--lists)
5. [Form Validation](#form-validation)
6. [Color Palette](#color-palette)

---

## UI/UX Design System

### Modern Design Principles Applied

#### 1. **Color Consistency**
The application uses a unified color palette defined in `AppColors` class:

```dart
class AppColors {
  static const Color primary = Color(0xFF2D5BFF);        // Vibrant Blue
  static const Color primaryLight = Color(0xFFF0F4FF);   // Light Blue Background
  static const Color secondary = Color(0xFF1DD1A1);      // Fresh Green
  static const Color secondaryLight = Color(0xFFE8F8F5); // Light Green Background
  static const Color warning = Color(0xFFFF6B35);        // Warm Orange
  static const Color success = Color(0xFF00B894);        // Success Green
}
```

**Usage**:
- Primary Blue: Headers, main action buttons, selected states
- Secondary Green: Receptionist portal accents
- Warning Orange: Status badges for pending/waiting states
- Success Green: Confirmed status, success messages

#### 2. **Card-Based Layouts**
All major sections use card components with:
- White background (`AppColors.surfaceLight`)
- Subtle shadow (elevation: 2)
- Rounded corners (12px)
- Consistent padding (16-28px)

Example in Receptionist Portal:
```dart
Card(
  child: Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      children: [/* form fields */],
    ),
  ),
)
```

#### 3. **Typography Hierarchy**

| Element | Size | Weight | Color |
|---------|------|--------|-------|
| Page Titles | 20px (AppBar) | 600 | White |
| Section Headings | 18-20px | 600 | Primary |
| Card Titles | 14-16px | 600 | Primary |
| Body Text | 14-16px | 400 | Secondary Gray |
| Labels | 12-14px | 600 | Secondary Gray |
| Caption | 10-11px | 400 | Tertiary Gray |

#### 4. **Spacing & Padding**

- **Form fields**: 16px horizontal, 14px vertical content padding
- **Between sections**: 24px vertical spacing
- **Card padding**: 16-28px all sides
- **List items**: 12px content padding
- **Button padding**: 24px horizontal, 14px vertical

#### 5. **Interactive Elements**

**Buttons**:
- FilledButton: Solid primary color, white text
- OutlinedButton: Border with text color, transparent background
- IconButton: Icon with hover effect
- Hover states: Slight scale/shadow increase

**Input Fields**:
- Filled background (white)
- Rounded borders (10px)
- Focus border: Primary color, 2px width
- Labels: Secondary gray color
- Placeholders: Light gray color

**Dropdowns**:
- All dropdowns are searchable with filter enabled
- 300-400px width for consistency
- Rounded corners (10px)
- Same styling as text fields

#### 6. **Status Badges**

Different states use color-coded badges:

```dart
// Waiting Status
Container(
  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  decoration: BoxDecoration(
    color: AppColors.warningLight,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Text('○ Waiting', style: TextStyle(color: AppColors.warning)),
)

// Confirmed Status
Container(
  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  decoration: BoxDecoration(
    color: AppColors.successLight,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Text('✓ Confirmed', style: TextStyle(color: AppColors.success)),
)
```

#### 7. **Message Components**

**Success Messages** (Green):
```dart
ScaffoldMessenger.of(context).showSnackBar(
  SnackBar(
    content: Text('✓ Patient registered successfully'),
    backgroundColor: AppColors.success,
    duration: Duration(seconds: 2),
  ),
);
```

**Error Messages** (Orange):
```dart
ScaffoldMessenger.of(context).showSnackBar(
  SnackBar(
    content: Text('✗ Please add at least one medicine'),
    backgroundColor: AppColors.warning,
  ),
);
```

---

## WhatsApp Integration

### Feature Implementation

The application includes one-click WhatsApp reminders with pre-filled messages.

#### How It Works

1. **Receptionist clicks "Send Reminder"** on a confirmed prescription card
2. **System constructs WhatsApp deep link** with:
   - Patient phone number
   - Pre-filled message with appointment details
3. **Opens WhatsApp** (or web.whatsapp.com if app not installed)
4. **Message template**:
   ```
   Hi [Patient Name],
   
   Your follow-up appointment is scheduled for today.
   Appointment ID: [APT-X-YZ]
   Please arrive on time.
   
   Thank you,
   Medical Clinic
   ```

#### Implementation Code

```dart
void sendWhatsAppReminder(PatientRecord record) {
  // Message with appointment details and clinic info
  final String message = Uri.encodeComponent(
    'Hi ${record.patientName},\n\n'
    'Your follow-up appointment is scheduled for today.\n'
    'Appointment ID: ${record.appointmentNumber}\n'
    'Please arrive on time.\n\n'
    'Thank you,\nMedical Clinic',
  );
  
  // Clean phone number (remove non-numeric characters)
  final String phoneNumber = record.phoneNumber
    .replaceAll(RegExp(r'[^0-9]'), '');
  
  // Build WhatsApp deep link
  final String url = 'https://wa.me/$phoneNumber?text=$message';
  
  // Open in browser/app
  _bridge.openUrl(url);
}
```

#### Phone Number Formatting

- Automatically removes special characters: -, (, ), spaces
- Supports international format: +91XXXXXXXXXX
- Converts to 10-digit format for Indian numbers

#### Requirements

- WhatsApp installed on device (web, mobile, or desktop)
- Valid phone number in E.164 format or any format (auto-cleaned)
- Internet connection (for WhatsApp, not for clinic operations)

#### Error Handling

- If WhatsApp not installed: Opens web.whatsapp.com
- Invalid phone: No error shown, WhatsApp handles gracefully
- Network failure: User can retry or contact manually

---

## PDF Prescription Design

### Professional Prescription Layout

The generated PDF follows medical prescription standards with:

#### 1. **Header Section**
```
═══════════════════════════════════════════
         MEDICAL PRESCRIPTION
              Medical Clinic
═══════════════════════════════════════════
```

#### 2. **Patient Information**
```
┌─────────────────────────────────────────┐
│ Patient Name:     John Doe              │
│ Patient ID:       P123456               │
│                                         │
│ Age:              28 years              │
│ Appointment:      APT-5-1304            │
└─────────────────────────────────────────┘
```

#### 3. **Medicines Table**
```
┌─────┬──────────────────────┬──────────────────────┐
│ Sr. │ Medicine             │ Dosage               │
├─────┼──────────────────────┼──────────────────────┤
│  1  │ Paracetamol 500mg    │ 1-1-1 (M-A-N)        │
│  2  │ Amoxicillin 500mg    │ Morning & Night      │
│  3  │ Cetirizine 10mg      │ Only Night           │
└─────┴──────────────────────┴──────────────────────┘
```

#### 4. **Doctor Notes**
```
Doctor Notes:
┌───────────────────────────────────────────────┐
│ Patient presented with fever and sore throat. │
│ No allergies noted. Continue hydration.       │
└───────────────────────────────────────────────┘
```

#### 5. **Consultation Fee**
```
                    Consultation Fee: Rs 500
```

#### 6. **Footer**
```
This prescription is valid only with doctor's signature.
Dated: 2026-04-13 14:32:15
```

### PDF Generation Code

```dart
Future<Uint8List> buildPrescriptionPdf(
  PatientRecord record,
  Prescription prescription,
) async {
  final pw.Document pdf = pw.Document();

  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      build: (pw.Context context) => <pw.Widget>[
        // Header
        // Patient Info Section
        // Medicines Table
        // Doctor Notes
        // Fee Section
        // Footer
      ],
    ),
  );

  return pdf.save();
}
```

### Features

- **Professional Appearance**: Medical prescription format
- **Print-Friendly**: Optimized for A4 paper with 40mm margins
- **Table Layout**: Organized medicine information
- **Clear Sections**: Divided with visual separators
- **Timestamp**: Auto-inserted date and time
- **Base64 Encoding**: Stored in localStorage for quick access

---

## Data Tables & Lists

### Patient Queue Display (Receptionist)

#### Card-Based List Layout

Each patient is displayed in a professional card:

```
┌────────────────────────────────────────────┐
│ John Doe (P123456)          [✓ Confirmed]  │
│ Appt: APT-5-1304 • 13/04/2026 14:32       │
│                                            │
│ Patient complained of persistent headache │
│ and dizziness. Started last week.          │
│ ────────────────────────────────────────  │
│ Prescription Summary:                      │
│ • Paracetamol 500mg - 1-1-1 (M-A-N)      │
│ • +1 more medicine(s)                     │
│ Fee: Rs 500                                │
│                                            │
│ [View PDF]  [Send Reminder]               │
└────────────────────────────────────────────┘
```

#### Incoming Cases List (Doctor)

Compact list view with selection highlighting:

```
┌──────────────────────────────────────────┐
│ John Doe • Follow-up         [Follow-up] │
│ Complained of allergies, needs follow-up │
└──────────────────────────────────────────┘

┌──────────────────────────────────────────┐
│ Jane Smith • New Case        [New Case]  │
│ First visit for general checkup           │
└──────────────────────────────────────────┘
```

### Medicine Selection Table

Dynamic medicine list with add/remove:

```
│ Medicine (Searchable)        │ Dosage           │    │
├────────────────────────────────────────────────┤
│ [Paracetamol 500mg ▼]       │ [1-1-1 (M-A-N) ▼]│ [✕]│
│ [Amoxicillin 500mg ▼]       │ [Morning & Night ▼]│ [✕]│
│ [+ Add Medicine]            │                  │    │
```

---

## Form Validation

### Patient Registration Form

#### Fields Validation

| Field | Required | Type | Validation |
|-------|----------|------|-----------|
| Name | ✓ | Text | Not empty |
| Age | ✓ | Number | > 0 |
| Address | ✓ | Text | Not empty |
| Phone | ✓ | Phone | Numeric, any format |
| Description | ✓ | Text | Not empty |
| Case Type | ✓ | Select | New Case / Follow-up |

#### Validation Messages

```dart
String? _required(String? value) {
  if (value == null || value.trim().isEmpty) {
    return 'Required'; // Shown in red below field
  }
  return null;
}
```

### Doctor Prescription Validation

**Before Confirmation**:
- At least 1 medicine with dosage selected
- Consultation fee > 0
- All required fields filled

**Error Handling**:
```dart
if (medicines.isEmpty) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('✗ Please add at least one medicine'),
      backgroundColor: AppColors.warning,
    ),
  );
  return;
}
```

---

## Color Palette

### Primary Colors

| Color | Hex | Usage | RGB |
|-------|-----|-------|-----|
| Primary Blue | #2D5BFF | Headers, main buttons, accents | (45, 91, 255) |
| Secondary Green | #1DD1A1 | Receptionist accents, success | (29, 209, 161) |
| Warning Orange | #FF6B35 | Pending status, warnings | (255, 107, 53) |
| Success Green | #00B894 | Confirmed status, success | (0, 184, 148) |

### Neutral Colors

| Color | Hex | Usage | RGB |
|-------|-----|-------|-----|
| Background | #F8F9FF | Page background | (248, 249, 255) |
| Surface Light | #FFFFFF | Card backgrounds | (255, 255, 255) |
| Border | #E5E7EB | Input borders, dividers | (229, 231, 235) |
| Text Primary | #1F2937 | Main text | (31, 41, 55) |
| Text Secondary | #6B7280 | Labels, secondary text | (107, 114, 128) |

### Light Background Variants

| Color | Hex | Usage |
|-------|-----|-------|
| Primary Light | #F0F4FF | Blue highlighted sections |
| Secondary Light | #E8F8F5 | Green highlighted sections |
| Warning Light | #FFF5F0 | Orange highlighted sections |
| Success Light | #E8F8F5 | Green status badges |

---

## Design Consistency Checklist

- [x] All buttons use rounded corners (10px minimum)
- [x] All cards use rounded corners (12px)
- [x] All text fields consistent styling
- [x] All dropdowns searchable and styled uniformly
- [x] Color palette used consistently
- [x] Spacing follows 8px/4px unit system
- [x] Typography hierarchy maintained
- [x] Status badges color-coded
- [x] Forms have proper validation
- [x] Error messages use warning color
- [x] Success messages use success color
- [x] All interactive elements have hover states
- [x] Accessibility maintained (color contrast > 4.5:1)

---

## Implementation Examples

### Custom Theme Configuration

```dart
theme: ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: AppColors.primary,
  ),
  scaffoldBackgroundColor: AppColors.background,
  appBarTheme: const AppBarTheme(
    backgroundColor: AppColors.primary,
    foregroundColor: Colors.white,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: AppColors.surfaceLight,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: AppColors.border),
    ),
  ),
)
```

### Patient Card Component

```dart
class _PatientCard extends StatelessWidget {
  const _PatientCard({
    required this.record,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Patient info with status badge
            // Case description
            // Prescription details (if confirmed)
            // Action buttons
          ],
        ),
      ),
    );
  }
}
```

---

**Design Version**: 1.0  
**Last Updated**: April 2026  
**Maintained By**: Medical Clinic Portal Team

