// test/widget_test.dart
// ─────────────────────────────────────────────────────────────────────────────
//  The previous contents of this file declared `main()` twice — an outer
//  `main()` whose body defined an inner `main()` that was never called. The
//  single `testWidgets` block therefore never ran, so the suite passed while
//  testing nothing.
//
//  It also tried to `Firebase.initializeApp()` inside a widget test, which
//  needs platform channels that the test binding does not provide.
//
//  These tests cover the pure logic extracted during the refactor: date keys
//  (which drive the daily token reset), phone normalisation (which drives the
//  WhatsApp links and patient-history grouping) and record deserialisation
//  (including the backwards-compatible field names).
// ─────────────────────────────────────────────────────────────────────────────

import 'package:doctor_portal/core/utils/date_x.dart';
import 'package:doctor_portal/core/utils/phone_x.dart';
import 'package:doctor_portal/services/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('dateKeyOf', () {
    test('is zero-padded YYYYMMDD', () {
      expect(dateKeyOf(DateTime(2026, 9, 8)), '20260908');
      expect(dateKeyOf(DateTime(2026, 12, 31)), '20261231');
    });

    test('changes at midnight, which is what resets the daily token counter', () {
      final lateNight = DateTime(2026, 9, 8, 23, 59, 59);
      final justAfter = DateTime(2026, 9, 9, 0, 0, 1);
      expect(dateKeyOf(lateNight), isNot(dateKeyOf(justAfter)));
    });

    test('is stable across times within the same day', () {
      expect(
        dateKeyOf(DateTime(2026, 9, 8, 0, 0)),
        dateKeyOf(DateTime(2026, 9, 8, 23, 59)),
      );
    });
  });

  group('isSameDay', () {
    test('ignores the time component', () {
      expect(
        isSameDay(DateTime(2026, 9, 8, 1), DateTime(2026, 9, 8, 22)),
        isTrue,
      );
    });

    test('distinguishes adjacent days', () {
      expect(isSameDay(DateTime(2026, 9, 8), DateTime(2026, 9, 9)), isFalse);
    });
  });

  group('parseFlexibleDate', () {
    test('reads ISO 8601 strings', () {
      expect(
        parseFlexibleDate('2026-09-08T15:05:00.000'),
        DateTime(2026, 9, 8, 15, 5),
      );
    });

    test('reads epoch milliseconds', () {
      final source = DateTime(2026, 9, 8, 15, 5);
      expect(parseFlexibleDate(source.millisecondsSinceEpoch), source);
    });
  });

  group('phone normalisation', () {
    test('digitsOnly strips punctuation and spaces', () {
      expect(digitsOnly('+91 98765-43210'), '919876543210');
    });

    test('toDialingNumber adds the country code exactly once', () {
      expect(toDialingNumber('9876543210', countryCode: '91'), '919876543210');
      expect(
        toDialingNumber('+91 98765 43210', countryCode: '91'),
        '919876543210',
      );
    });

    test('toDialingNumber returns null for an undialable number', () {
      expect(toDialingNumber('12345'), isNull);
      expect(toDialingNumber(''), isNull);
    });

    test('maskPhone leaves only the last four digits', () {
      expect(maskPhone('9876543210'), '••••••3210');
    });

    test('maskPhone does not pad a short number into looking longer', () {
      expect(maskPhone('321'), '321');
    });

    test('phoneKeyOf groups the same number typed differently', () {
      expect(phoneKeyOf('98765 43210'), phoneKeyOf('9876543210'));
    });
  });

  group('PatientRecord.fromJson', () {
    Map<String, dynamic> baseJson() => <String, dynamic>{
      'patientId': 'PA3210',
      'patientName': 'Priya Anand',
      'age': 34,
      'address': '12 MG Road',
      'phoneNumber': '9876543210',
      'caseDescription': 'Recurring headache',
      'caseType': 'New Case',
      'createdAt': '2026-09-08T15:05:00.000',
      'appointmentNumber': '20260908-014',
    };

    test('round-trips through toJson', () {
      final record = PatientRecord.fromJson(baseJson(), id: 'rec1');
      final again = PatientRecord.fromJson(record.toJson(), id: 'rec1');

      expect(again.patientName, record.patientName);
      expect(again.phoneNumber, record.phoneNumber);
      expect(again.appointmentNumber, record.appointmentNumber);
      expect(again.createdAt, record.createdAt);
      expect(again.status, record.status);
    });

    test('defaults a missing status to pending', () {
      final record = PatientRecord.fromJson(baseJson(), id: 'rec1');
      expect(record.status, RecordStatus.pending);
    });

    test('maps the legacy "registered" status to pending', () {
      final json = baseJson()..['status'] = 'registered';
      expect(
        PatientRecord.fromJson(json, id: 'rec1').status,
        RecordStatus.pending,
      );
    });

    test('reads a confirmed status', () {
      final json = baseJson()..['status'] = 'confirmed';
      expect(
        PatientRecord.fromJson(json, id: 'rec1').status,
        RecordStatus.confirmed,
      );
    });

    test('survives a record with no follow-up date', () {
      final record = PatientRecord.fromJson(baseJson(), id: 'rec1');
      expect(record.followUpDate, isNull);
      expect(record.followUpStatus, FollowUpStatus.none);
      expect(record.formattedFollowUpDate, isNull);
    });
  });

  group('Prescription.fromJson', () {
    test('accepts the legacy confirmedAt key as createdAt', () {
      final prescription = Prescription.fromJson(<String, dynamic>{
        'doctorNotes': 'Rest and fluids',
        'medicines': <dynamic>[],
        'consultationFee': 500,
        'confirmedAt': '2026-09-08T15:30:00.000',
      });
      expect(prescription.createdAt, DateTime(2026, 9, 8, 15, 30));
    });

    test('prefers createdAt when both keys are present', () {
      final prescription = Prescription.fromJson(<String, dynamic>{
        'doctorNotes': '',
        'medicines': <dynamic>[],
        'consultationFee': 500,
        'createdAt': '2026-09-08T15:30:00.000',
        'confirmedAt': '2020-01-01T00:00:00.000',
      });
      expect(prescription.createdAt, DateTime(2026, 9, 8, 15, 30));
    });
  });

  group('PatientHistory', () {
    PatientRecord recordAt(DateTime when, {double? fee}) {
      return PatientRecord(
        id: when.toIso8601String(),
        patientId: 'PA3210',
        patientName: 'Priya Anand',
        age: 34,
        address: '12 MG Road',
        phoneNumber: '9876543210',
        caseDescription: 'Recurring headache',
        caseType: 'New Case',
        status: fee == null ? RecordStatus.pending : RecordStatus.confirmed,
        createdAt: when,
        appointmentNumber: '${dateKeyOf(when)}-001',
        prescription: fee == null
            ? null
            : Prescription(
                doctorNotes: '',
                medicines: const [],
                consultationFee: fee,
                createdAt: when,
              ),
      );
    }

    test('lastVisit is the newest visit, given newest-first ordering', () {
      final newest = recordAt(DateTime(2026, 9, 8));
      final oldest = recordAt(DateTime(2024, 1, 2));
      final history = PatientHistory(
        phoneNumber: '9876543210',
        patientName: 'Priya Anand',
        visits: [newest, oldest],
      );

      expect(history.lastVisit?.createdAt, DateTime(2026, 9, 8));
      expect(history.visitCount, 2);
      expect(history.isReturning, isTrue);
    });

    test('a single visit is not a returning patient', () {
      final history = PatientHistory(
        phoneNumber: '9876543210',
        patientName: 'Priya Anand',
        visits: [recordAt(DateTime(2026, 9, 8))],
      );
      expect(history.isReturning, isFalse);
    });

    test('totalFeePaid sums only visits that have a prescription', () {
      final history = PatientHistory(
        phoneNumber: '9876543210',
        patientName: 'Priya Anand',
        visits: [
          recordAt(DateTime(2026, 9, 8), fee: 500),
          recordAt(DateTime(2026, 3, 2), fee: 1000),
          recordAt(DateTime(2025, 7, 1)), // pending, no fee yet
        ],
      );
      expect(history.totalFeePaid, 1500);
    });
  });
}
