import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/promo_product_catalog.dart';
import '../../models/promo_code.dart';
import '../../services/zabka_html_parser.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import 'formatters.dart';

export 'add_voucher_sheet.dart' show showAddVoucherSheet;

Future<void> showAddManualCardSheet(
  BuildContext context,
  WalletController controller, {
  PromoCatalogId? initialCatalog,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _AddManualCardSheet(
      controller: controller,
      initialCatalog: initialCatalog,
    ),
  );
}

Future<void> showBulkAddPromoCodesSheet(
  BuildContext context,
  WalletController controller, {
  PromoCampaign initialCampaign = PromoCampaign.gamingZabka,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _BulkAddPromoCodesSheet(
      controller: controller,
      initialCampaign: initialCampaign,
    ),
  );
}

class _AddManualCardSheet extends StatefulWidget {
  const _AddManualCardSheet({
    required this.controller,
    this.initialCatalog,
  });

  final WalletController controller;
  final PromoCatalogId? initialCatalog;

  @override
  State<_AddManualCardSheet> createState() => _AddManualCardSheetState();
}

class _ManualCardPreset {
  const _ManualCardPreset({
    required this.label,
    required this.scopeValue,
    this.catalog,
    this.defaultBalanceGrosze,
    this.defaultExpiryRaw,
    this.termsUrl,
    this.hintBanner,
  });

  final String label;
  final String scopeValue;
  final PromoCatalogId? catalog;
  final int? defaultBalanceGrosze;
  final String? defaultExpiryRaw;
  final String? termsUrl;
  final String? hintBanner;
}

class _AddManualCardSheetState extends State<_AddManualCardSheet> {
  static const List<_ManualCardPreset> _presets = [
    _ManualCardPreset(
      label: 'Mikołaj / Mondelez (20 zł)',
      scopeValue: 'Mikołaj / Mondelez',
      catalog: PromoCatalogId.mondelezMikolaj,
      defaultBalanceGrosze: 2000,
      defaultExpiryRaw: '30.01.2027',
      termsUrl: 'https://gameticon.com/mikolaj/',
      hintBanner:
          'Karta 20 zł z Żappki (do 30.01.2027). Słodycze Mondelez + karty gamingowe bez Steam.',
    ),
    _ManualCardPreset(
      label: '7Days (20 zł)',
      scopeValue: '7Days',
      catalog: PromoCatalogId.sevenDaysGaming,
      defaultBalanceGrosze: 2000,
    ),
    _ManualCardPreset(
      label: 'Milka / Gaming (30 zł)',
      scopeValue: 'Milka / Gaming',
      catalog: PromoCatalogId.milkaNussbeisserGaming,
      defaultBalanceGrosze: 3000,
    ),
    _ManualCardPreset(
      label: 'Uniwersalna',
      scopeValue: 'Karta uniwersalna',
    ),
  ];

  final _formKey = GlobalKey<FormState>();
  final _numberCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  final _scopeCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  _ManualCardPreset? _selectedPreset;
  DateTime? _selectedExpiry;
  String? _selectedGroup;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCatalog != null) {
      final preset = _presets
          .where((p) => p.catalog == widget.initialCatalog)
          .firstOrNull;
      if (preset != null) {
        _applyPreset(preset);
      }
    }
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _pinCtrl.dispose();
    _balanceCtrl.dispose();
    _expiryCtrl.dispose();
    _scopeCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(_ManualCardPreset preset) {
    _selectedPreset = preset;
    _scopeCtrl.text = preset.scopeValue;
    if (preset.defaultBalanceGrosze != null) {
      final zl = preset.defaultBalanceGrosze! ~/ 100;
      final gr = preset.defaultBalanceGrosze! % 100;
      _balanceCtrl.text = '$zl,${gr.toString().padLeft(2, '0')}';
    }
    if (preset.defaultExpiryRaw != null) {
      final parsed = ZabkaHtmlParser.parseFlexibleDate(preset.defaultExpiryRaw);
      if (parsed != null) {
        _selectedExpiry = parsed;
        _expiryCtrl.text = AppFormatters.date(parsed);
      }
    } else {
      _selectedExpiry = null;
      _expiryCtrl.clear();
    }
  }

  Future<void> _pickExpiryDate() async {
    final now = DateTime.now();
    final initial = _selectedExpiry ?? now.add(const Duration(days: 60));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(DateTime(2024)) ? now : initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedExpiry = picked;
        _expiryCtrl.text = AppFormatters.date(picked);
      });
    }
  }

  Future<void> _pasteCardFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clip?.text?.trim() ?? '';
    if (raw.isEmpty || !mounted) return;
    HapticFeedback.selectionClick();

    // If user copied a snippet containing both card number and PIN (e.g. "6012... PIN: 1234"),
    // fill both fields cleanly; otherwise paste digits into card number.
    final pinMatch = RegExp(
      r'pin\s*[:\-–]?\s*(\d{4})\b',
      caseSensitive: false,
    ).firstMatch(raw);
    final withoutPin =
        pinMatch != null ? raw.replaceFirst(pinMatch.group(0)!, ' ') : raw;
    final cardDigitsMatch =
        RegExp(r'(?:\d[\s\-]?){8,}').firstMatch(withoutPin);
    final digits = (cardDigitsMatch?.group(0) ?? withoutPin)
        .replaceAll(RegExp(r'\D'), '');

    setState(() {
      if (digits.isNotEmpty) {
        _numberCtrl.text = digits;
      }
      if (pinMatch != null && _pinCtrl.text.trim().isEmpty) {
        _pinCtrl.text = pinMatch.group(1)!;
      }
    });
  }

  Future<void> _openTermsUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final parsedBalance = _balanceCtrl.text.trim().isEmpty
        ? null
        : ZabkaHtmlParser.parseAmountToGrosze(_balanceCtrl.text);
    final parsedExpiry = _expiryCtrl.text.trim().isNotEmpty
        ? (ZabkaHtmlParser.parseFlexibleDate(_expiryCtrl.text) ??
            _selectedExpiry)
        : null;

    await widget.controller.addOrUpdateManualCard(
      cardNumber: _numberCtrl.text,
      pin: _pinCtrl.text,
      balanceGrosze: parsedBalance,
      expiresAt: parsedExpiry,
      productScope: _scopeCtrl.text,
      customGroup: _selectedGroup,
      notes: _notesCtrl.text,
    );

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Zapisano kartę.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = widget.controller.groups;
    final colors = AppColors.of(context);
    final activePreset = _selectedPreset;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                activePreset?.catalog == PromoCatalogId.mondelezMikolaj
                    ? 'Dodaj kartę Mikołaj / Mondelez'
                    : 'Dodaj kartę Żabka',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in _presets)
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        preset.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _selectedPreset == preset,
                      onSelected: (selected) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (!selected) {
                            _selectedPreset = null;
                          } else {
                            _applyPreset(preset);
                          }
                        });
                      },
                    ),
                ],
              ),
              if (activePreset?.hintBanner != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.subtleSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.redeem,
                        size: 18,
                        color: Color(0xFFB71C1C),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          activePreset!.hintBanner!,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.mutedText,
                          ),
                        ),
                      ),
                      if (activePreset.termsUrl != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () =>
                              _openTermsUrl(activePreset.termsUrl!),
                          child: const Text(
                            'Regulamin',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              TextFormField(
                controller: _numberCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Numer karty *',
                  hintText: 'np. 6012345678901234',
                  suffixIcon: IconButton(
                    tooltip: 'Wklej ze schowka',
                    icon: const Icon(Icons.content_paste, size: 18),
                    onPressed: _pasteCardFromClipboard,
                  ),
                ),
                validator: (val) {
                  final digits = (val ?? '').replaceAll(RegExp(r'\D'), '');
                  if (digits.length < 4) {
                    return 'Podaj poprawny numer karty (same cyfry).';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _pinCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      decoration: const InputDecoration(
                        labelText: 'PIN (4 cyfry) *',
                        counterText: '',
                      ),
                      validator: (val) {
                        final digits = (val ?? '').replaceAll(RegExp(r'\D'), '');
                        if (digits.length != 4) {
                          return '4 cyfry';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _balanceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Saldo (opcjonalnie)',
                        hintText: 'np. 20,00',
                        suffixText: 'zł',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _scopeCtrl,
                      onChanged: (_) {
                        if (_selectedPreset != null &&
                            _scopeCtrl.text.trim() !=
                                _selectedPreset!.scopeValue) {
                          setState(() => _selectedPreset = null);
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Typ / promocja (opcjonalnie)',
                        hintText: 'np. Mikołaj / Mondelez, 7Days, Milka',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _expiryCtrl,
                      decoration: InputDecoration(
                        labelText: 'Ważna do',
                        hintText: 'DD.MM.RRRR',
                        suffixIcon: IconButton(
                          tooltip: 'Wybierz datę',
                          icon: const Icon(Icons.calendar_today, size: 17),
                          onPressed: _pickExpiryDate,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (groups.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: _selectedGroup,
                  decoration: const InputDecoration(
                    labelText: 'Moja grupa (opcjonalnie)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Bez grupy'),
                    ),
                    ...groups.map(
                      (g) => DropdownMenuItem<String?>(
                        value: g.name,
                        child: Text(g.name),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() => _selectedGroup = v),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notatka (opcjonalnie)',
                  hintText: 'np. z promocji Żappka',
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving ? null : _submit,
                icon: const Icon(Icons.save),
                label: Text(_saving ? 'Zapisywanie...' : 'Zapisz kartę'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BulkAddPromoCodesSheet extends StatefulWidget {
  const _BulkAddPromoCodesSheet({
    required this.controller,
    required this.initialCampaign,
  });

  final WalletController controller;
  final PromoCampaign initialCampaign;

  @override
  State<_BulkAddPromoCodesSheet> createState() =>
      _BulkAddPromoCodesSheetState();
}

class _BulkAddPromoCodesSheetState extends State<_BulkAddPromoCodesSheet> {
  late PromoCampaign _campaign;
  final _codesCtrl = TextEditingController();
  final _pinOverrideCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _campaign = widget.initialCampaign;
  }

  @override
  void dispose() {
    _codesCtrl.dispose();
    _pinOverrideCtrl.dispose();
    super.dispose();
  }

  int get _detectedCount =>
      WalletController.parsePromoCodes(_codesCtrl.text).length;

  Future<void> _submit() async {
    if (_detectedCount == 0) return;
    final overridePin = _pinOverrideCtrl.text.trim();
    if (_campaign == PromoCampaign.gamingZabka &&
        overridePin.isNotEmpty &&
        !RegExp(r'^[0-9]{6}$').hasMatch(overridePin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('PIN dostępu musi mieć dokładnie 6 cyfr.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final result = await widget.controller.addPromoCodesBulk(
      campaign: _campaign,
      rawText: _codesCtrl.text,
      customAccessPin:
          _campaign == PromoCampaign.gamingZabka && overridePin.isNotEmpty
              ? overridePin
              : null,
    );

    if (!mounted) return;
    Navigator.of(context).pop();

    final parts = <String>[];
    if (result.added > 0) parts.add('dodano ${result.added} nowych');
    if (result.reassigned > 0) {
      parts.add('przeniesiono ${result.reassigned} z innej kampanii');
    }
    if (result.skipped > 0 && parts.isNotEmpty) {
      parts.add('pominięto ${result.skipped} duplikatów');
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          parts.isNotEmpty
              ? 'Kody (${_campaign.label}): ${parts.join(', ')}.'
              : 'Wszystkie podane kody są już w tej kampanii lub zostały zrealizowane.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final defaultPin = widget.controller.settings.defaultAccessPin;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Dodaj kody promocyjne',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SegmentedButton<PromoCampaign>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: PromoCampaign.gamingZabka,
                  label: Text('Gaming', overflow: TextOverflow.ellipsis),
                  icon: Icon(Icons.sports_esports, size: 18),
                ),
                ButtonSegment(
                  value: PromoCampaign.sevenDaysGameticon,
                  label: Text('7Days', overflow: TextOverflow.ellipsis),
                  icon: Icon(Icons.bakery_dining, size: 18),
                ),
                ButtonSegment(
                  value: PromoCampaign.pepsiGrajOSzame,
                  label: Text('Pepsi', overflow: TextOverflow.ellipsis),
                  icon: Icon(Icons.local_pizza, size: 18),
                ),
              ],
              selected: {_campaign},
              onSelectionChanged: (set) => setState(() => _campaign = set.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _codesCtrl,
              maxLines: 6,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: _campaign == PromoCampaign.pepsiGrajOSzame
                    ? 'Wklej kody spod zawleczek'
                    : 'Wklej kody',
                helperText: 'Oddziel nową linią, przecinkiem lub spacją',
                hintText: switch (_campaign) {
                  PromoCampaign.gamingZabka =>
                    'ABC1234567, DEF8901234\nGHI5678901 JKL2345678',
                  PromoCampaign.sevenDaysGameticon =>
                    'KOD7DAYS01, KOD7DAYS02\nKOD7DAYS03 KOD7DAYS04',
                  PromoCampaign.pepsiGrajOSzame =>
                    'PEPSI001, PEPSI002\nPEPSI003 PEPSI004',
                  PromoCampaign.other => 'KOD001, KOD002\nKOD003 KOD004',
                },
                alignLabelWithHint: true,
              ),
            ),
            if (_campaign == PromoCampaign.gamingZabka) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _pinOverrideCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: 'Inny 6-cyfrowy PIN (opcjonalnie)',
                  helperText: defaultPin.isNotEmpty
                      ? 'Domyślnie użyje PIN-u z Ustawień ($defaultPin)'
                      : 'Ustaw domyślny PIN w Ustawieniach albo wpisz tutaj',
                  counterText: '',
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: (_saving || _detectedCount == 0) ? null : _submit,
              icon: const Icon(Icons.playlist_add),
              label: Text(
                _saving
                    ? 'Dodawanie...'
                    : 'Dodaj do kolejki ($_detectedCount)',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
