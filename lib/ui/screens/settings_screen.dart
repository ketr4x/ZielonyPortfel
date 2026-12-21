import 'package:flutter/material.dart';

import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final WalletController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const List<int> _groupPalette = [
    0xFF006837,
    0xFF1565C0,
    0xFF6A1B9A,
    0xFFD84315,
    0xFF00838F,
    0xFFEF6C00,
    0xFF2E7D32,
    0xFF37474F,
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final settings = ctrl.settings;
        final colors = AppColors.of(context);

        return Scaffold(
          appBar: AppBar(title: const Text('Ustawienia')),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
              // Appearance / Dark Mode
              const _SectionTitle('Wygląd'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Motyw aplikacji',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('System'),
                            icon: Icon(Icons.brightness_auto, size: 18),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('Jasny'),
                            icon: Icon(Icons.light_mode_outlined, size: 18),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('Ciemny'),
                            icon: Icon(Icons.dark_mode_outlined, size: 18),
                          ),
                        ],
                        selected: {ctrl.themeMode},
                        onSelectionChanged: (set) =>
                            ctrl.setThemeMode(set.first),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Backup & Data Safety section
              const _SectionTitle('Kopia zapasowa'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.folder_special,
                        color: colors.accentText,
                      ),
                      title: const Text('Folder automatycznej kopii'),
                      subtitle: Text(
                        settings.autoBackupFolderName != null
                            ? '${settings.autoBackupFolderName}\nOstatnia kopia: ${AppFormatters.dateTime(settings.lastBackupAt)}'
                            : 'Nie wybrano — kopia zapisuje się tylko w aplikacji.',
                      ),
                      isThreeLine: settings.autoBackupFolderName != null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (settings.autoBackupFolderName != null)
                            IconButton(
                              tooltip: 'Odłącz folder kopii',
                              icon: Icon(
                                Icons.link_off,
                                color: colors.mutedText,
                              ),
                              onPressed: () async {
                                await ctrl.clearAutoBackupFolder();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Odłączono folder automatycznej kopii.',
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                          FilledButton.tonal(
                            onPressed: () async {
                              final picked =
                                  await ctrl.pickAndConfigureAutoBackupFolder();
                              if (context.mounted && picked != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Folder kopii: ${picked.name}',
                                    ),
                                  ),
                                );
                              }
                            },
                            child: Text(
                              settings.autoBackupFolderName == null
                                  ? 'Wybierz'
                                  : 'Zmień',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (settings.lastBackupError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          settings.lastBackupError!,
                          style: TextStyle(
                            color: colors.dangerText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              final res = await ctrl.runBackupNow();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    res.error ??
                                        (res.safSaved
                                            ? 'Kopia zapasowa zapisana.'
                                            : 'Zapisano kopię w aplikacji.'),
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.backup),
                            label: const Text('Zrób kopię teraz'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await ctrl.backupService.exportAndShareJson();
                            },
                            icon: const Icon(Icons.ios_share),
                            label: const Text('Eksportuj kopię'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => _importJson(context),
                            icon: const Icon(Icons.file_upload_outlined),
                            label: const Text('Importuj kopię'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Gamingcards settings
              const _SectionTitle('Gamingcards'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.pin, color: Color(0xFF00838F)),
                      title: const Text('Domyślny 6-cyfrowy PIN'),
                      subtitle: Text(
                        settings.defaultAccessPin.isNotEmpty
                            ? 'Ustawiony: ${settings.defaultAccessPin}'
                            : 'Wymagany przy aktywacji kodów Gamingcards',
                      ),
                      trailing: TextButton(
                        onPressed: () => _editDefaultPin(context),
                        child: const Text('Zmień'),
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Odstęp między kodami',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text(
                                '${(settings.gamingRequestDelayMs / 1000).toStringAsFixed(1)} s',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.accentText,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: settings.gamingRequestDelayMs.toDouble(),
                            min: 1000,
                            max: 4000,
                            divisions: 6,
                            label:
                                '${(settings.gamingRequestDelayMs / 1000).toStringAsFixed(1)} s',
                            onChanged: (v) =>
                                ctrl.setGamingRequestDelayMs(v.round()),
                          ),
                          Text(
                            'Zalecane 1,5–3,0 s, żeby uniknąć tymczasowej blokady na stronie.',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Checkout & wallet automation settings
              const _SectionTitle('Kasa i portfel'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.brightness_high),
                      title: const Text('Maksymalna jasność przy kasie'),
                      subtitle: const Text(
                        'Zwiększa jasność i utrzymuje włączony ekran podczas skanowania.',
                      ),
                      value: settings.checkoutMaxBrightness,
                      onChanged: ctrl.setCheckoutMaxBrightness,
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.archive_outlined),
                      title: const Text('Archiwizuj zużyte karty'),
                      subtitle: const Text(
                        'Automatycznie przenosi karty z saldem 0,00 zł do archiwum.',
                      ),
                      value: settings.autoArchiveDepleted,
                      onChanged: ctrl.setAutoArchiveDepleted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Custom Groups
              Row(
                children: [
                  const Expanded(child: _SectionTitle('Moje grupy kart')),
                  TextButton.icon(
                    onPressed: () => _addGroupDialog(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Nowa grupa'),
                  ),
                ],
              ),
              Card(
                child: ctrl.groups.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Brak własnych grup. Możesz je dodać np. na „Weekend” albo „Kawa”.',
                          style: TextStyle(
                            color: colors.mutedText,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          for (var i = 0; i < ctrl.groups.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            ListTile(
                              leading: CircleAvatar(
                                radius: 14,
                                backgroundColor:
                                    Color(ctrl.groups[i].colorValue),
                              ),
                              title: Text(ctrl.groups[i].name),
                              trailing: IconButton(
                                tooltip: 'Usuń grupę',
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: colors.dangerText,
                                ),
                                onPressed: () => _confirmDeleteGroup(
                                  context,
                                  ctrl.groups[i].name,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  'Zielony Portfel • ${ctrl.cards.length} kart/bonów • ${ctrl.promoCodes.length} kodów',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.mutedText,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _importJson(BuildContext context) async {
    try {
      final stats = await widget.controller.importBackupFromFile();
      if (!context.mounted || stats == null) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import zakończony'),
          content: Text(
            'Zaimportowano kopię bez usuwania obecnych danych:\n\n'
            '• Nowe karty i bony: ${stats.cardsAdded}\n'
            '• Zaktualizowane: ${stats.cardsUpdated}\n'
            '• Nowe kody: ${stats.promoCodesAdded}\n'
            '• Zaktualizowane kody: ${stats.promoCodesUpdated}\n'
            '• Nowe grupy: ${stats.groupsAdded}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Błąd importu: $e')),
      );
    }
  }

  Future<void> _editDefaultPin(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _PinInputDialog(
        title: 'Domyślny 6-cyfrowy PIN',
        labelText: '6 cyfr (dla gaming.zabka.pl)',
        initialValue: widget.controller.settings.defaultAccessPin,
        allowEmpty: true,
      ),
    );
    if (result != null) {
      await widget.controller.setDefaultAccessPin(result);
    }
  }

  Future<void> _addGroupDialog(BuildContext context) async {
    final result = await showDialog<({String name, int color})>(
      context: context,
      builder: (_) => _AddGroupDialog(palette: _groupPalette),
    );
    if (result != null && result.name.trim().isNotEmpty) {
      await widget.controller.addOrUpdateGroup(result.name, result.color);
    }
  }

  Future<void> _confirmDeleteGroup(BuildContext context, String name) async {
    final assignedCount = widget.controller.cards
        .where((c) => c.customGroup == name)
        .length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usunąć grupę?'),
        content: Text(
          assignedCount > 0
              ? 'Grupa „$name” zostanie usunięta. Z $assignedCount kart zostanie zdjęta etykieta tej grupy (same karty pozostaną w portfelu).'
              : 'Usunąć grupę „$name”?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await widget.controller.deleteGroup(name);
    }
  }
}

class _PinInputDialog extends StatefulWidget {
  const _PinInputDialog({
    required this.title,
    required this.labelText,
    required this.initialValue,
    required this.allowEmpty,
  });

  final String title;
  final String labelText;
  final String initialValue;
  final bool allowEmpty;

  @override
  State<_PinInputDialog> createState() => _PinInputDialogState();
}

class _PinInputDialogState extends State<_PinInputDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _ctrl.text.trim();
    if ((widget.allowEmpty && val.isEmpty) ||
        RegExp(r'^[0-9]{6}$').hasMatch(val)) {
      Navigator.of(context).pop(val);
    } else {
      setState(() => _error = 'Wpisz dokładnie 6 cyfr.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: 'np. 123456',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

class _AddGroupDialog extends StatefulWidget {
  const _AddGroupDialog({required this.palette});

  final List<int> palette;

  @override
  State<_AddGroupDialog> createState() => _AddGroupDialogState();
}

class _AddGroupDialogState extends State<_AddGroupDialog> {
  final _nameCtrl = TextEditingController();
  late int _selectedColor;

  @override
  void initState() {
    super.initState();
    _selectedColor = widget.palette.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nowa grupa kart'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Nazwa grupy',
              hintText: 'np. Szybkie zakupy',
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: widget.palette.map((colorVal) {
              final isSelected = _selectedColor == colorVal;
              return GestureDetector(
                onTap: () => setState(() => _selectedColor = colorVal),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(colorVal),
                  child: isSelected
                      ? const Icon(
                          Icons.check,
                          color: Colors.white,
                          size: 18,
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isNotEmpty) {
              Navigator.of(context).pop((name: name, color: _selectedColor));
            }
          },
          child: const Text('Dodaj'),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 13,
          letterSpacing: 0.3,
          color: AppColors.of(context).mutedText,
        ),
      ),
    );
  }
}
