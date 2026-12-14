/// Local-first SharedPreferences store for progress-window settings, theme, and
/// language so both Options and detached `--progress` child processes work even
/// when the daemon is unreachable.
library;

import 'package:shared_preferences/shared_preferences.dart';

class LocalUiPrefs {
  const LocalUiPrefs({
    this.showProgressWindow = true,
    this.showCompletionDialog = true,
    this.maxProgressWindows = 3,
    this.keepProgressStandby = true,
    this.theme = 'system',
    this.language = 'en',
  });

  final bool showProgressWindow;
  final bool showCompletionDialog;
  final int maxProgressWindows;
  final bool keepProgressStandby;
  final String theme;
  final String language;

  static const String kShowProgressWindow = 'novadrop.show_progress_window';
  static const String kShowCompletionDialog = 'novadrop.show_completion_dialog';
  static const String kMaxProgressWindows = 'novadrop.max_progress_windows';
  static const String kKeepProgressStandby = 'novadrop.keep_progress_standby';
  static const String kTheme = 'novadrop.theme';
  static const String kLanguage = 'novadrop.language';

  static Future<LocalUiPrefs> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return LocalUiPrefs(
        showProgressWindow: prefs.getBool(kShowProgressWindow) ?? true,
        showCompletionDialog: prefs.getBool(kShowCompletionDialog) ?? true,
        maxProgressWindows:
            (prefs.getInt(kMaxProgressWindows) ?? 3).clamp(1, 10),
        keepProgressStandby: prefs.getBool(kKeepProgressStandby) ?? true,
        theme: prefs.getString(kTheme) ?? 'system',
        language: prefs.getString(kLanguage) ?? 'en',
      );
    } catch (_) {
      return const LocalUiPrefs();
    }
  }

  static Future<void> save({
    bool? showProgressWindow,
    bool? showCompletionDialog,
    int? maxProgressWindows,
    bool? keepProgressStandby,
    String? theme,
    String? language,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (showProgressWindow != null) {
        await prefs.setBool(kShowProgressWindow, showProgressWindow);
      }
      if (showCompletionDialog != null) {
        await prefs.setBool(kShowCompletionDialog, showCompletionDialog);
      }
      if (maxProgressWindows != null) {
        await prefs.setInt(
          kMaxProgressWindows,
          maxProgressWindows.clamp(1, 10),
        );
      }
      if (keepProgressStandby != null) {
        await prefs.setBool(kKeepProgressStandby, keepProgressStandby);
      }
      if (theme != null && theme.isNotEmpty) {
        await prefs.setString(kTheme, theme);
      }
      if (language != null && language.isNotEmpty) {
        await prefs.setString(kLanguage, language);
      }
    } catch (_) {}
  }
}
