import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  SettingsService(this._prefs);

  static const _keyDefaultAccessPin = 'default_access_pin';
  static const _keyAutoBackupTreeUri = 'auto_backup_tree_uri';
  static const _keyAutoBackupFolderName = 'auto_backup_folder_name';
  static const _keyLastBackupAt = 'last_backup_at';
  static const _keyLastBackupError = 'last_backup_error';
  static const _keyCheckoutMaxBrightness = 'checkout_max_brightness';
  static const _keyGamingDelayMs = 'gaming_request_delay_ms';
  static const _keyThemeMode = 'theme_mode';
  static const _keyCollapsedCardGroups = 'collapsed_card_groups';
  static const _keyCardSortMode = 'card_sort_mode';
  static const _keyAutoArchiveDepleted = 'auto_archive_depleted';
  static const _keyPlannerTxCount = 'planner_tx_count';

  final SharedPreferences _prefs;

  static Future<SettingsService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService(prefs);
  }

  String get defaultAccessPin => _prefs.getString(_keyDefaultAccessPin) ?? '';

  Future<void> setDefaultAccessPin(String pin) async {
    await _prefs.setString(_keyDefaultAccessPin, pin.trim());
  }

  String? get autoBackupTreeUri => _prefs.getString(_keyAutoBackupTreeUri);

  String? get autoBackupFolderName =>
      _prefs.getString(_keyAutoBackupFolderName);

  Future<void> setAutoBackupFolder({String? uri, String? name}) async {
    if (uri == null || uri.isEmpty) {
      await _prefs.remove(_keyAutoBackupTreeUri);
      await _prefs.remove(_keyAutoBackupFolderName);
    } else {
      await _prefs.setString(_keyAutoBackupTreeUri, uri);
      await _prefs.setString(_keyAutoBackupFolderName, name ?? uri);
    }
  }

  DateTime? get lastBackupAt {
    final raw = _prefs.getString(_keyLastBackupAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  String? get lastBackupError => _prefs.getString(_keyLastBackupError);

  Future<void> recordBackupStatus({DateTime? at, String? error}) async {
    if (at != null) {
      await _prefs.setString(_keyLastBackupAt, at.toIso8601String());
    }
    if (error == null || error.isEmpty) {
      await _prefs.remove(_keyLastBackupError);
    } else {
      await _prefs.setString(_keyLastBackupError, error);
    }
  }

  bool get checkoutMaxBrightness =>
      _prefs.getBool(_keyCheckoutMaxBrightness) ?? true;

  Future<void> setCheckoutMaxBrightness(bool value) async {
    await _prefs.setBool(_keyCheckoutMaxBrightness, value);
  }

  int get gamingRequestDelayMs => _prefs.getInt(_keyGamingDelayMs) ?? 2000;

  Future<void> setGamingRequestDelayMs(int ms) async {
    await _prefs.setInt(_keyGamingDelayMs, ms.clamp(1000, 5000));
  }

  ThemeMode get themeMode {
    return switch (_prefs.getString(_keyThemeMode)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_keyThemeMode, value);
  }

  Set<String> get collapsedCardGroups =>
      (_prefs.getStringList(_keyCollapsedCardGroups) ?? const <String>[])
          .toSet();

  Future<void> setCollapsedCardGroups(Set<String> keys) async {
    final sorted = keys.toList()..sort();
    await _prefs.setStringList(_keyCollapsedCardGroups, sorted);
  }

  String get cardSortModeName => _prefs.getString(_keyCardSortMode) ?? 'smart';

  Future<void> setCardSortModeName(String modeName) async {
    await _prefs.setString(_keyCardSortMode, modeName);
  }

  bool get autoArchiveDepleted =>
      _prefs.getBool(_keyAutoArchiveDepleted) ?? false;

  Future<void> setAutoArchiveDepleted(bool value) async {
    await _prefs.setBool(_keyAutoArchiveDepleted, value);
  }

  int get plannerTransactionCount =>
      (_prefs.getInt(_keyPlannerTxCount) ?? 1).clamp(1, 4);

  Future<void> setPlannerTransactionCount(int count) async {
    await _prefs.setInt(_keyPlannerTxCount, count.clamp(1, 4));
  }
}
