import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/ai/focusy_local_engine.dart';
import 'package:zwanane/core/models/app_review_model.dart';
import 'package:zwanane/core/models/focusy_quiz_model.dart';
import 'package:zwanane/core/models/focusy_session.dart';
import 'package:zwanane/core/models/print_job_model.dart';
import 'package:zwanane/core/models/uplite_models.dart';
import 'package:zwanane/services/receipts/mreceipt_workbench_service.dart';

void main() {
  group('Pillar 1 — Qprint Domain Model & Digital Receipt', () {
    test('uses exact Qprint pricing (\$1=R15, R2 B&W, R5 Colour, R5 Typing, R15 CV)', () {
      expect(PrintJob.defaultExchangeRateZarPerUsd, 15.0);
      expect(PrintServiceType.blackPrint.defaultPriceZar, 2.0);
      expect(PrintServiceType.colourPrint.defaultPriceZar, 5.0);
      expect(PrintServiceType.typing.defaultPriceZar, 5.0);
      expect(PrintServiceType.cvWriting.defaultPriceZar, 15.0);
      expect(PrintResourceType.redInk.defaultCostZar, 75.0);
      expect(PrintResourceType.blueInk.defaultCostZar, 75.0);
      expect(PrintResourceType.yellowInk.defaultCostZar, 75.0);
      expect(PrintResourceType.paper.defaultCostZar, 75.0);
    });

    test('tracks physical original document return safeguard & builds digital receipt', () {
      final now = DateTime(2026, 12, 22, 10, 30);
      final job = PrintJob(
        id: 'j-1',
        clientName: 'Kayla',
        serviceType: PrintServiceType.blackPrint,
        quantity: 3,
        pricePerUnit: 2.0,
        totalPrice: 6.0,
        status: PrintJobStatus.printing,
        paymentStatus: PrintPaymentStatus.paid,
        amountPaid: 6.0,
        notes: '3 copies birth certificate',
        docSource: 'physical',
        originalReturned: false,
        createdAt: now,
        updatedAt: now,
      );

      expect(job.isPhysicalOriginal, isTrue);
      expect(job.needsOriginalReturn, isTrue);
      final receipt = job.buildDigitalReceipt(exchangeRate: 15.0);
      expect(receipt, contains('Kayla'));
      expect(receipt, contains('3 copies birth certificate'));
      expect(receipt, contains('R 6.00'));
      expect(receipt, contains('Held for return'));

      final released = job.copyWith(
        status: PrintJobStatus.completed,
        originalReturned: true,
      );
      expect(released.needsOriginalReturn, isFalse);
      expect(released.buildDigitalReceipt(), contains('Returned ✓'));
    });

    test('round-trips new PrintJob fields cleanly for legacy/P2P compatibility', () {
      final now = DateTime.now();
      final job = PrintJob(
        id: 'j-legacy',
        clientName: 'Walk-in',
        serviceType: PrintServiceType.colourPrint,
        quantity: 2,
        pricePerUnit: 5.0,
        totalPrice: 10.0,
        status: PrintJobStatus.cancelled,
        lostReason: 'No Colour Ink',
        createdAt: now,
        updatedAt: now,
      );
      expect(job.isUnavailableLoss, isTrue);
      final restored = PrintJob.fromMap(job.toMap());
      expect(restored.docSource, 'phone');
      expect(restored.lostReason, 'No Colour Ink');
    });
  });

  group('Pillar 2 — mReceipt Currency Normalization & CSV Parser', () {
    test('normalizes mixed USD, ZAR, and ZWG accurately', () {
      final rToUsd = MReceiptWorkbenchService.convertAmount(
        amount: 150.0,
        fromCurrency: 'R',
        targetCurrency: '\$',
        zarPerUsd: 15.0,
        zwgPerUsd: 30.0,
      );
      expect(rToUsd, closeTo(10.0, 0.001));

      final usdToZwg = MReceiptWorkbenchService.convertAmount(
        amount: 5.0,
        fromCurrency: '\$',
        targetCurrency: 'ZWG',
        zarPerUsd: 15.0,
        zwgPerUsd: 30.0,
      );
      expect(usdToZwg, closeTo(150.0, 0.001));
    });

    test('parses quoted CSV fields with embedded commas safely', () {
      final cols = MReceiptWorkbenchService.parseCsvLine(
        'id-1,2026-12-22,"Apples, Milk, Bread",OK Mart,Groceries,\$,12.50,"Weekly, fresh",false',
      );
      expect(cols.length, 9);
      expect(cols[2], 'Apples, Milk, Bread');
      expect(cols[3], 'OK Mart');
      expect(cols[6], '12.50');
    });
  });

  group('Pillar 4 — Focusy AI Greetings, Quiz Intent, Validation & Local Grading', () {
    test('recognizes low-signal greetings so session titles never lock onto hi', () {
      expect(FocusySession.isLowSignalGreeting('hi'), isTrue);
      expect(FocusySession.isLowSignalGreeting('Hey!'), isTrue);
      expect(FocusySession.isLowSignalGreeting('what is computational modelling'), isFalse);
    });

    test('detects natural quiz requests and enforces 5-question max JSON validation', () {
      expect(FocusyLocalEngine.isQuizIntent('quiz me on computational modelling'), isTrue);
      expect(FocusyLocalEngine.isQuizIntent('give me a 5 question quiz'), isTrue);
      expect(FocusyLocalEngine.isQuizIntent('what is a finite state machine'), isFalse);

      // Even if LLM emits 7 questions wrapped in markdown fences, validator strictly caps at 5
      const raw = '''```json
      {
        "topic": "SCS 2209 Modelling",
        "questions": [
          {"id":"q1","type":"mcq","question":"Question 1 full text?","options":["A","B","C","D"],"correct_index":9,"explanation":"Bounds test"},
          {"id":"q2","type":"mcq","question":"Question 2 full text?","options":["A","B","C","D"],"correct_index":1,"explanation":"ok"},
          {"id":"q3","type":"mcq","question":"Question 3 full text?","options":["A","B","C","D"],"correct_index":2,"explanation":"ok"},
          {"id":"q4","type":"mcq","question":"Question 4 full text?","options":["A","B","C","D"],"correct_index":0,"explanation":"ok"},
          {"id":"q5","type":"synthesis","question":"Explain Monte Carlo simulation briefly.","model_answer":"Uses random sampling to estimate complex numerical outcomes.","key_points":["random","sampling","estimate"]},
          {"id":"q6","type":"mcq","question":"Overflow question 6?","options":["A","B"],"correct_index":0,"explanation":"trimmed"}
        ]
      }
      ```''';
      final parsed = FocusyLocalEngine.parseAndValidateQuizJson(
        rawJson: raw,
        courseCode: 'SCS 2209',
        fallbackTopic: 'Fallback',
        sourceOrigin: 'my_notes',
      );
      expect(parsed, isNotNull);
      expect(parsed!.questions.length, 5);
      // Out-of-bounds correct_index (9) safely clamped to 3!
      expect(parsed.questions.first.correctIndex, 3);

      // Q5 local 0-token Feynman grading
      final q5 = parsed.questions.last;
      final good = FocusyQuizSet.gradeSynthesisLocally(
        q5,
        'It uses repeated random sampling to estimate numerical results.',
      );
      final weak = FocusyQuizSet.gradeSynthesisLocally(q5, 'idk');
      expect(good.passed, isTrue);
      expect(weak.passed, isFalse);
    });
  });

  group('Pillars 5 & 6 — App Reviews & Uplite Settings', () {
    test('round-trips AppReviewModel for both Liked and Bug feedback tracks', () {
      final now = DateTime.now();
      final bug = AppReviewModel(
        id: 'rev-1',
        feedbackType: 'bug',
        rating: 4,
        area: 'Uplite',
        message: 'Check banner spacing on narrow phones',
        appVersion: 'v1.1.4+17',
        deviceName: 'Linux',
        platform: 'linux',
        createdAt: now,
        updatedAt: now,
      );
      final restored = AppReviewModel.fromMap(bug.toMap());
      expect(restored.isBug, isTrue);
      expect(restored.rating, 4);
      expect(restored.area, 'Uplite');
    });

    test('UpliteSettings respects overnight quiet hours cleanly', () {
      const settings = UpliteSettings(quietStartHour: 23, quietEndHour: 6);
      expect(settings.isQuietHour(DateTime(2026, 12, 22, 23, 30)), isTrue);
      expect(settings.isQuietHour(DateTime(2026, 12, 22, 3, 0)), isTrue);
      expect(settings.isQuietHour(DateTime(2026, 12, 22, 10, 0)), isFalse);
    });
  });
}
