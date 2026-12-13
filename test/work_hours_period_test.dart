import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paragraf_do_kapsy/models/contract_model.dart';
import 'package:paragraf_do_kapsy/models/work_shift_model.dart';
import 'package:paragraf_do_kapsy/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('paragraf/native'),
            (MethodCall call) async {
      if (call.method == 'areNotificationsEnabled') return true;
      if (call.method == 'isOnline') return false;
      return true;
    });
  });

  test('Yearly and monthly worked hours are calculated strictly by shift date', () async {
    final appState = AppState();
    await appState.init();

    const contractId = 'dpp_period_test';
    await appState.addContract(
      Contract(
        id: contractId,
        companyName: 'Test s.r.o.',
        jobTitle: 'Brigádník',
        contractType: ContractType.dpp,
        hourlyWage: 250,
        startDate: DateTime(2024, 1, 1),
      ),
    );

    final now = DateTime.now();
    final previousMonth = now.month > 1
        ? DateTime(now.year, now.month - 1, 10)
        : DateTime(now.year, 2, 10);

    // 1. Shift from a past year (8. 1. 2024)
    await appState.addShift(
      WorkShift(
        id: 'shift_2024',
        contractId: contractId,
        date: DateTime(2024, 1, 8),
        hours: 12.0,
        description: 'Směna 2024',
        hourlyRate: 250,
      ),
    );

    // 2. Shift from another month in current year
    await appState.addShift(
      WorkShift(
        id: 'shift_other_month',
        contractId: contractId,
        date: previousMonth,
        hours: 8.5,
        description: 'Směna jiný měsíc',
        hourlyRate: 250,
      ),
    );

    // 3. Shift in current month & current year
    await appState.addShift(
      WorkShift(
        id: 'shift_current_month',
        contractId: contractId,
        date: DateTime(now.year, now.month, 5),
        hours: 6.0,
        description: 'Směna tento měsíc',
        hourlyRate: 250,
      ),
    );

    // Current year includes only current-year shifts (8.5 + 6.0 = 14.5), NOT 2024
    expect(appState.getTotalHoursForContract(contractId, year: now.year), 14.5);
    // Year 2024 includes only the 2024 shift
    expect(appState.getTotalHoursForContract(contractId, year: 2024), 12.0);
    // Current month includes only the current-month shift (6.0)
    expect(
      appState.getMonthlyHoursForContract(
        contractId,
        year: now.year,
        month: now.month,
      ),
      6.0,
    );
    // January 2024 includes only the 2024 shift
    expect(
      appState.getMonthlyHoursForContract(contractId, year: 2024, month: 1),
      12.0,
    );
  });
}
