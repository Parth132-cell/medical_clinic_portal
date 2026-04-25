# Quick Start Guide - Medical Clinic Portal

## 🚀 5-Minute Setup

### Step 1: Install Dependencies
```bash
cd /home/evoflutter/flutter-projects/doctor_portal
flutter pub get
```

### Step 2: Run the Application
```bash
flutter run -d chrome
```

This will:
- Compile the Flutter web app
- Open in Chrome browser
- Display the role selection page

### Step 3: Open Both Portals

**Method 1: Click "Open Portal" Buttons**
- Click "Open Portal" under Receptionist
- Right-click the button and select "Open Link in New Tab"
- Repeat for Doctor Portal

**Method 2: Manual URLs** (if buttons don't work)
- Receptionist: `http://localhost:<port>/?role=receptionist`
- Doctor: `http://localhost:<port>/?role=doctor`

---

## 💡 Typical Workflow (2 minutes)

### 1️⃣ Receptionist: Register a Patient (30 seconds)

1. **Switch to Receptionist Portal** (left tab)
2. **Fill the form**:
   - Name: `John Doe`
   - Age: `28`
   - Address: `123 Main St, City`
   - Phone: `+91 9876543210` (any format)
   - Case Description: `Patient with fever and cough`
   - Case Type: `New Case`
3. **Click "Register Patient"**
4. ✅ Green success message appears
5. Patient appears in queue on the right with **"○ Waiting"** status

### 2️⃣ Doctor: Review and Prescribe (1 minute)

1. **Switch to Doctor Portal** (right tab)
2. **Left panel**: Click on "John Doe" in the cases list
3. **Right panel**: You see patient details and case description
4. **Add prescription**:
   - **Doctor Notes**: Type observations (optional but recommended)
   - **Medicine 1**: Select "Paracetamol 500mg" → Dosage "1-1-1"
   - **Medicine 2**: Select "Cetirizine 10mg" → Dosage "Only Night"
   - **Fee**: Select "500" (quick preset) or Custom amount
5. **Click "Confirm Prescription"**
6. ✅ Green success message: "Prescription confirmed"
7. PDF automatically generated and stored

### 3️⃣ Receptionist: Hand Over to Patient (30 seconds)

1. **Switch back to Receptionist Portal**
2. **Auto-updated**: Patient card now shows **"✓ Confirmed"** status
3. **Prescription preview** shows medicines and fee
4. **Action buttons**:
   - **"View PDF"**: Opens prescription in new tab
   - **"Print"**: Use browser print from the PDF tab (Ctrl+P or Cmd+P)
   - **"Send Reminder"**: Opens WhatsApp with appointment details

---

## 📱 WhatsApp Reminder Demo

1. Patient confirmed and shows in receptionist portal
2. Click **"Send Reminder"** button
3. WhatsApp opens (or web.whatsapp.com if app not installed)
4. Pre-filled message appears:
   ```
   Hi John Doe,
   
   Your follow-up appointment is scheduled for today.
   Appointment ID: APT-1-1304
   Please arrive on time.
   
   Thank you,
   Medical Clinic
   ```
5. Patient receives message instantly
6. ✅ Seamless workflow complete!

---

## 🎨 UI Features to Notice

### Color Coding
- **Blue (#2D5BFF)**: Primary buttons, headers
- **Green (#1DD1A1)**: Receptionist portal, success actions
- **Orange (#FF6B35)**: Pending/waiting status
- **Gray**: Secondary text and borders

### Status Indicators
- **○ Waiting**: Patient registered, awaiting doctor
- **✓ Confirmed**: Doctor completed, ready for patient

### Input Fields
- Rounded corners (10px)
- Clear labels and placeholders
- Blue focus border
- Red validation messages

### Cards & Sections
- Clean white cards with subtle shadows
- Organized information layout
- Professional spacing (24px sections)

---

## 🐛 Common Issues & Solutions

### Issue: WhatsApp Not Opening
**Solution**:
- Ensure WhatsApp is installed on your device
- Try manually: `https://wa.me/919876543210?text=Hi`
- Check browser pop-up permissions

### Issue: Data Not Syncing Between Tabs
**Solution**:
- Refresh both tabs (F5)
- Ensure both tabs use the same host/port (for example `http://localhost:<port>/`)
- Check browser localStorage is enabled
- Close and reopen tabs if needed

### Issue: PDF Not Downloading
**Solution**:
- Check browser download settings
- Disable pop-up blocker
- Try in incognito/private mode
- Check browser console for errors

### Issue: App Won't Compile
**Solution**:
```bash
flutter clean
flutter pub get
flutter run -d chrome
```

---

## 🔧 Development Commands

```bash
# Run the app
flutter run -d chrome

# Run tests
flutter test

# Static analysis
flutter analyze

# Full rebuild
flutter clean && flutter pub get && flutter run -d chrome

# Check for updates
flutter pub outdated

# Format code
dart format lib/ test/

# View logs
flutter logs
```

---

## 📁 Project Structure

```
doctor_portal/
├── lib/
│   ├── main.dart                          # Main application
│   ├── platform_bridge/
│   │   ├── platform_bridge.dart           # Abstract interface
│   │   ├── platform_bridge_web.dart       # Web implementation
│   │   └── platform_bridge_stub.dart      # Non-web fallback
│   └── ...
├── test/
│   └── widget_test.dart                   # Smoke tests
├── pubspec.yaml                            # Dependencies
├── README.md                               # User guide
├── DESIGN_GUIDE.md                         # Design system
├── ENHANCEMENTS.md                         # What's new
└── QUICK_START.md                          # This file
```

---

## 🎯 Next Steps

### For Testing
1. Create multiple test patients
2. Test with different case types
3. Try various medicine combinations
4. Test PDF printing
5. Verify cross-tab sync

### For Deployment
1. Build for production: `flutter build web --release`
2. Deploy to hosting service
3. Configure SSL/HTTPS
4. Set up backup of localStorage

### For Customization
1. Edit `medicineCatalog` to add more medicines
2. Modify `AppColors` for different color scheme
3. Update consultation fee presets
4. Add custom case types
5. Adjust PDF layout

---

## 📞 Troubleshooting

### Port Already in Use
```bash
# Kill process on port 52375
# Linux/Mac:
lsof -ti:52375 | xargs kill -9

# Windows:
netstat -ano | findstr :52375
taskkill /PID <PID> /F
```

### Browser Caching Issues
- Clear cache and cookies
- Hard refresh: Ctrl+Shift+R (Windows) or Cmd+Shift+R (Mac)
- Use incognito mode

### LocalStorage Full
- Delete browser cache
- Export data if available
- Clear localStorage manually in DevTools

---

## ✨ Tips & Tricks

### Speed Up Testing
- Use shorter names (reduces typing)
- Copy-paste phone numbers: `9876543210`
- Use preset fee amounts (500/1000)

### Professional Setup
- Use realistic patient data
- Add detailed case descriptions
- Include doctor notes
- Use correct phone format

### Offline Usage
- No internet needed after first load
- All data stored locally
- Works offline indefinitely
- Perfect for rural clinics

---

## 📊 Performance Tips

- **Close unused tabs**: Reduces memory usage
- **Clear browser cache**: Improves loading speed
- **Use Chrome**: Fastest performance
- **Don't use VPN**: Better local network speed

---

## 🔐 Data Safety

**Important**: 
- Data stored in browser localStorage only
- Clearing browser cache = data loss
- No automatic backups
- **Recommendation**: Export data regularly (future feature)

**Local Only**:
- No data sent to external servers
- Completely offline operation
- Private and secure

---

## 🎓 Learning Resources

- **Flutter**: https://flutter.dev
- **Material Design**: https://material.io
- **PDF Package**: https://pub.dev/packages/pdf
- **WhatsApp Business API**: https://www.whatsapp.com/business/

---

## 📋 Checklist for First Run

- [ ] Flutter installed (`flutter doctor`)
- [ ] Chrome/Chromium installed
- [ ] Cloned/downloaded project
- [ ] Ran `flutter pub get`
- [ ] Started app with `flutter run -d chrome`
- [ ] Opened both portals in separate tabs
- [ ] Registered a test patient
- [ ] Added prescription in doctor portal
- [ ] Viewed PDF prescription
- [ ] Tested WhatsApp reminder
- [ ] Data synced between tabs ✓

---

## 🚀 You're Ready!

The application is now fully set up and ready to use. Start with the workflow above and explore all features. For detailed information, refer to:

- **README.md** - Complete feature documentation
- **DESIGN_GUIDE.md** - Design system details
- **ENHANCEMENTS.md** - What's new in v1.0

**Enjoy using the Medical Clinic Portal!** 🏥

---

**Version**: 1.0  
**Last Updated**: April 2026  
**Status**: Production Ready

