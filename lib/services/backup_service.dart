import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/wallet_repository.dart';
import '../models/card_group.dart';
import '../models/gift_card.dart';
import '../models/promo_code.dart';
import 'native_bridge.dart';
import 'settings_service.dart';

class BackupResult {
  const BackupResult({
    required this.localSaved,
    required this.safSaved,
    this.error,
  });

  final bool localSaved;
  final bool safSaved;
  final String? error;
}

class BackupService {
  BackupService({
    required this.db,
    required this.settings,
  });

  static const int currentSchemaVersion = 1;
  static const String autoBackupFileName = 'zielony_portfel_backup.json';

  final WalletRepository db;
  final SettingsService settings;

  Future<String> buildBackupJson() async {
    final cards = await db.getAllGiftCards();
    final promoCodes = await db.getAllPromoCodes();
    final groups = await db.getAllGroups();

    final payload = {
      'app': 'zielony_portfel',
      'schema_version': currentSchemaVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'groups': groups.map((g) => g.toBackupJson()).toList(),
      'promo_codes': promoCodes.map((p) => p.toBackupJson()).toList(),
      'gift_cards': cards.map((c) => c.toBackupJson()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Writes backup both to internal app storage and (if configured) to the user's SAF folder.
  Future<BackupResult> runAutoBackup() async {
    try {
      final jsonStr = await buildBackupJson();
      var localSaved = false;
      var safSaved = false;
      String? error;

      // 1. Always maintain a local fallback snapshot inside app documents.
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        final file =
            File(p.join(docsDir.path, 'zielony_portfel_auto_backup.json'));
        final tmpFile = File('${file.path}.tmp');
        await tmpFile.writeAsString(jsonStr, flush: true);
        await tmpFile.rename(file.path);
        localSaved = true;
      } catch (e) {
        error = 'Błąd lokalnej kopii: $e';
      }

      // 2. If user selected a SAF folder, write directly there too.
      final treeUri = settings.autoBackupTreeUri;
      if (treeUri != null && treeUri.isNotEmpty) {
        safSaved = await NativeBridge.writeBackupToFolder(
          treeUri: treeUri,
          fileName: autoBackupFileName,
          content: jsonStr,
        );
        if (!safSaved) {
          error =
              'Nie udało się zapisać kopii w wybranym folderze. Wybierz folder ponownie w Ustawieniach.';
        }
      }

      await settings.recordBackupStatus(
        at: (localSaved || safSaved) ? DateTime.now() : null,
        error: error,
      );

      return BackupResult(
        localSaved: localSaved,
        safSaved: safSaved,
        error: error,
      );
    } catch (e) {
      await settings.recordBackupStatus(error: 'Błąd tworzenia kopii: $e');
      return BackupResult(localSaved: false, safSaved: false, error: '$e');
    }
  }

  /// Creates a timestamped JSON export file and opens the system share sheet.
  Future<File> exportAndShareJson() async {
    final jsonStr = await buildBackupJson();
    final tempDir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File(p.join(tempDir.path, 'zielony_portfel_$stamp.json'));
    await file.writeAsString(jsonStr, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'Kopia zapasowa Zielony Portfel ($stamp)',
      ),
    );
    return file;
  }

  /// Picks a JSON backup file via Android SAF and merges its contents non-destructively into SQLite.
  Future<MergeImportStats?> pickAndImportJson() async {
    final jsonText = await NativeBridge.pickJsonFileContent();
    if (jsonText == null || jsonText.trim().isEmpty) return null;

    final stats = await importFromJsonString(jsonText);
    await runAutoBackup();
    return stats;
  }

  Future<MergeImportStats> importFromJsonString(String jsonText) async {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Nieprawidłowy format pliku kopii JSON.');
    }

    final rawGroups = decoded['groups'];
    final rawPromoCodes = decoded['promo_codes'];
    final rawCards = decoded['gift_cards'];

    final groups = rawGroups is List
        ? rawGroups
            .whereType<Map>()
            .map((e) => CardGroup.fromBackupJson(Map<String, dynamic>.from(e)))
            .toList()
        : <CardGroup>[];

    final promoCodes = rawPromoCodes is List
        ? rawPromoCodes
            .whereType<Map>()
            .map((e) => PromoCode.fromBackupJson(Map<String, dynamic>.from(e)))
            .toList()
        : <PromoCode>[];

    final cards = rawCards is List
        ? rawCards
            .whereType<Map>()
            .map((e) => GiftCard.fromBackupJson(Map<String, dynamic>.from(e)))
            .toList()
        : <GiftCard>[];

    return db.mergeBackupData(
      groups: groups,
      promoCodes: promoCodes,
      cards: cards,
    );
  }
}
