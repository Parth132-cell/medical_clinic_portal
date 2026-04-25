import 'package:doctor_portal/main.dart';
import 'package:doctor_portal/services/clinic_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void main() {
    TestWidgetsFlutterBinding.ensureInitialized();

    testWidgets('Loads clinic code screen on first launch', (
      WidgetTester tester,
    ) async {
      await Firebase.initializeApp();

      SharedPreferences.setMockInitialValues({});

      final prefs = await SharedPreferences.getInstance();

      // controller can be null on first launch
      await tester.pumpWidget(MyApp(controller: null, prefs: prefs));

      await tester.pumpAndSettle();

      // ✅ Correct expectations
      expect(find.text('Welcome'), findsOneWidget);
      expect(
        find.text('Enter your clinic code to get started.'),
        findsOneWidget,
      );
      expect(find.text('Clinic Code'), findsOneWidget);
    });
  }
}
