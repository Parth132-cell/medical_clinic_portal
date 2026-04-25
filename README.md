# Medical Clinic Portal - Offline Web App

A Flutter web application for seamless offline clinic operations with dual portals for Receptionists and Doctors.

## Features

### ✨ Core Workflow
- **Dual Portal System**: Separate role-based interfaces (Receptionist & Doctor) working locally
- **Real-time Sync**: Cross-tab communication using BroadcastChannel and localStorage
- **Offline-First**: 100% local operation - no internet required
- **Auto-Generated IDs**: Unique Patient ID and Appointment Numbers
- **Instant Handoff**: Patient data flows immediately from receptionist to doctor

### 👥 Receptionist Portal
- **Patient Registration Form** with fields:
  - Patient Name, Age, Address, Phone Number
  - Case Description
  - Case Type (New Case / Follow-up)
- **Automatic ID Generation**: Unique Patient ID + Appointment Number
- **Patient Queue**: Real-time list of registered patients with status
- **WhatsApp Reminder Integration**: 
  - One-click reminder button
  - Pre-filled message with appointment details
  - Deep link to WhatsApp (works on any device with WhatsApp installed)
- **Prescription Viewing**: Final prescriptions from doctor with PDF download
- **Professional Patient Cards**: Status badges, medicine preview, fee information

### 🏥 Doctor Portal
- **Incoming Cases Queue**: Real-time list of new patients
- **Detailed Case Review**:
  - Patient information card
  - Original case description
  - Doctor notes input field
- **Medicine Management**:
  - Searchable medicine dropdown (10 common medicines pre-loaded)
  - Dosage selection with presets:
    - 1-1-1 (Morning-Afternoon-Night)
    - Morning & Night
    - Only Night
    - Once a day
  - Add/Remove medicines dynamically
- **Consultation Fee**:
  - Quick selection (Rs 500, Rs 1000)
  - Custom amount option
- **Prescription Confirmation**: Validates all fields before generation

### 📄 Prescription PDF
- **Professional Design**:
  - Medical prescription header
  - Patient information section
  - Medicines table with dosage instructions
  - Doctor notes section
  - Consultation fee display
- **Print-Friendly**: Optimized layout for printing
- **Automatic Generation**: Created on confirmation with all details

### 🎨 UI/UX Improvements
- **Modern Color Palette**:
  - Primary: Vibrant Blue (#2D5BFF)
  - Secondary: Fresh Green (#1DD1A1)
  - Accent: Warm Orange (#FF6B35)
  - Neutral grays for text and borders
- **Card-Based Layouts**: Clean, organized information sections
- **Rounded Corners**: 10-12px border radius for modern look
- **Consistent Spacing**: 8px unit-based spacing throughout
- **Typography**: Clear hierarchy with semibold titles and secondary colors
- **Interactive Elements**: Hover effects on tiles, status badges, color-coded buttons
- **Responsive Design**: Works on desktop, laptop, and tablet screens
- **Accessibility**: Proper color contrast, clear labels, intuitive navigation

### 🔄 Local Communication
- **localStorage**: Persistent patient data storage
- **BroadcastChannel**: Cross-tab real-time sync
- **Fallback Mechanism**: storage event listener for compatibility
- **Automatic Sync**: All changes propagate instantly across tabs

## Installation & Setup

### Prerequisites
- Flutter 3.9+
- Chrome or compatible web browser
- Internet (only for initial setup, not required for running)

### Installation

```bash
# Clone or navigate to the project
cd /home/evoflutter/flutter-projects/doctor_portal

# Get dependencies
flutter pub get

# Run on Chrome web
flutter run -d chrome
```

## Usage

### Starting the Application

1. **Launch the App**:
   ```bash
   flutter run -d chrome
   ```

2. **Role Selection Page**:
   - You'll see two portal options
   - Click "Open Portal" under each role

3. **Open Both Tabs**:
   - **Right-click → Open Link in New Tab** on "Open Portal" buttons
   - Or manually enter URLs with query parameters (use the same host/port shown by `flutter run`):
     - Receptionist: `http://localhost:<port>/?role=receptionist`
     - Doctor: `http://localhost:<port>/?role=doctor`

### Receptionist Workflow

1. **Register Patient**:
   - Fill in all fields (Name, Age, Address, Phone, Description)
   - Select Case Type (New Case / Follow-up)
   - Click "Register Patient"
   - Patient appears in the queue with "Waiting" status

2. **Send WhatsApp Reminder**:
   - Patient card shows "Send Reminder" button
   - Click to open WhatsApp with pre-filled message
   - Message includes appointment ID and clinic details

3. **Print Prescription**:
   - Click "View PDF" button
   - PDF opens in new tab
   - Print directly from browser

### Doctor Workflow

1. **View Incoming Cases**:
   - Left panel shows all pending patients
   - Click a patient to open their case

2. **Review Patient**:
   - Top section shows patient info card
   - Case description displayed
   - Appointment details visible

3. **Add Prescription**:
   - Write doctor notes
   - Click "Add Medicine" to add medicines
   - Select medicine from searchable dropdown
   - Select dosage from dropdown
   - Repeat for multiple medicines
   - Delete button to remove medicine

4. **Set Consultation Fee**:
   - Choose preset (500/1000) or Custom
   - If custom, enter the amount in Rs

5. **Confirm Prescription**:
   - Click "Confirm Prescription"
   - System validates all required fields
   - PDF generated automatically
   - Data syncs to Receptionist Portal

## Architecture

### Data Models
- **PatientRecord**: Complete patient information with timestamps
- **Prescription**: Doctor's prescription with medicines and notes
- **PrescriptionMedicine**: Individual medicine with dosage
- **RecordStatus**: Enum for patient workflow (Registered → Confirmed)

### State Management
- **ClinicController**: Central controller using ChangeNotifier
- **AnimatedBuilder**: Reactive UI updates on data changes
- **Local Persistence**: JSON serialization to localStorage

### Platform Bridge
- **platform_bridge.dart**: Abstract interface
- **platform_bridge_web.dart**: Web implementation (BroadcastChannel, localStorage)
- **platform_bridge_stub.dart**: Non-web fallback (for testing)

### PDF Generation
- **pdf package**: Professional PDF creation
- **Table layout**: For medicines with proper formatting
- **Print-ready**: Optimized for A4 paper

## Medicine Catalog

Pre-loaded medicines (add more in `medicineCatalog` list):
- Paracetamol 500mg
- Amoxicillin 500mg
- Azithromycin 250mg
- Cetirizine 10mg
- Pantoprazole 40mg
- Metformin 500mg
- Amlodipine 5mg
- ORS Sachet
- Cough Syrup
- Vitamin D3

## Dosage Presets

Quick dosage options:
- 1-1-1 (Morning-Afternoon-Night)
- Morning & Night
- Only Night
- Once a day

## Testing

```bash
# Run all tests
flutter test

# Run with verbose output
flutter test -v

# Run specific test
flutter test test/widget_test.dart
```

## Analysis

```bash
# Static code analysis
flutter analyze

# Check for security vulnerabilities
flutter pub outdated
```

## Data Persistence

### Storage Keys
- `doctor_portal_records_v1`: Main patient and prescription data (JSON array)
- Uses browser localStorage for persistence

### Sync Channel
- `doctor_portal_sync_channel`: BroadcastChannel for cross-tab notifications
- Triggers reload when data changes in another tab

## WhatsApp Integration

### Implementation
- Uses WhatsApp deep linking: `https://wa.me/<PHONE>?text=<MESSAGE>`
- Phone number cleaned of non-numeric characters
- Message contains:
  - Patient name
  - Appointment ID
  - Clinic name
  - Professional greeting

### Requirements
- WhatsApp installed on device (web, mobile, or desktop app)
- Valid phone number (international format handled automatically)

## Performance Optimizations

- **Lazy Loading**: Patient lists only render visible items
- **Efficient Sync**: Only broadcasts when data actually changes
- **Base64 Encoding**: PDFs stored efficiently in localStorage
- **Minified Colors**: Using constants for theme consistency

## Browser Compatibility

- ✅ Chrome/Chromium (recommended)
- ✅ Firefox
- ✅ Safari
- ✅ Edge
- ⚠️ BroadcastChannel may not work in very old browsers (falls back to storage events)

## Limitations & Future Enhancements

### Current Limitations
- Data stored in localStorage only (limited to ~5-10MB)
- No user authentication
- No backup/export mechanism
- No medicine search/import feature
- Single clinic support

### Potential Enhancements
1. **User Authentication**: Login for security
2. **Data Export**: Export patient records as CSV/Excel
3. **Medicine Import**: Upload custom medicine list (JSON/CSV)
4. **Appointment Scheduling**: Calendar integration
5. **Report Generation**: Daily/monthly patient reports
6. **Multi-Clinic Support**: Switch between multiple clinics
7. **Patient History**: Previous visit records and diagnoses
8. **SMS Reminders**: Alternative to WhatsApp
9. **Payment Integration**: Track payment status
10. **Analytics Dashboard**: Patient statistics and trends

## Troubleshooting

### WhatsApp Not Opening
- Check if WhatsApp is installed on device
- Verify phone number is valid
- Check browser permissions
- Try opening manually: `https://wa.me/XXXXXXXXXX`

### Data Not Syncing Between Tabs
- Ensure both tabs are on the same device/browser
- Check that localStorage is enabled in browser
- Try refreshing both tabs
- Close and reopen tabs if sync fails

### PDF Download Not Working
- Check browser download settings
- Ensure pop-ups are not blocked
- Try opening in incognito/private mode
- Check browser console for errors

### Patient Data Lost
- localStorage is cleared when cache is cleared
- Use Export feature (if available) regularly
- Keep browser cache clear only manually, not on exit

## Support & Contact

For issues or feature requests, please refer to the project documentation or contact your system administrator.

## License

This application is built for offline clinic operations. All data remains local and is never transmitted externally.

---

**Version**: 1.0.0 Enhanced  
**Last Updated**: April 2026  
**Status**: Production Ready

