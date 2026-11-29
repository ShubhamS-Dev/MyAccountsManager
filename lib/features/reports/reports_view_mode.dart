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
