import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/settings_providers.dart';

const reportsViewModeSettingKey = 'reports.view_mode';

final storedReportsViewModeProvider = StreamProvider<String?>((ref) {
  return ref
      .watch(settingsRepositoryProvider)
      .watchValue(reportsViewModeSettingKey);
});

final reportsViewModeProvider =
    NotifierProvider<ReportsViewModeNotifier, String>(
      ReportsViewModeNotifier.new,
    );

class ReportsViewModeNotifier extends Notifier<String> {
  @override
  String build() {
    final stored = ref.watch(storedReportsViewModeProvider).valueOrNull;
    return stored == 'simple' ? 'simple' : 'detailed';
  }

  Future<void> set(String mode) {
    state = mode;
    return ref
        .read(settingsRepositoryProvider)
        .setValue(reportsViewModeSettingKey, mode);
  }
}

/// Bumped by Home's expense card; Reports' Simple view resets to the current
/// month's expenses for all accounts whenever this changes.
final reportsCurrentMonthRequestProvider =
    NotifierProvider<ReportsCurrentMonthRequest, int>(
      ReportsCurrentMonthRequest.new,
    );

class ReportsCurrentMonthRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}
