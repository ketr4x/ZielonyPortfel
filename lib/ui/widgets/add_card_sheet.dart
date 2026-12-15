import 'package:flutter/material.dart';

import '../../models/promo_code.dart';
import '../../services/zabka_html_parser.dart';
import '../../state/wallet_controller.dart';

export 'add_voucher_sheet.dart' show showAddVoucherSheet;

Future<void> showAddManualCardSheet(
  BuildContext context,
  WalletController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _AddManualCardSheet(controller: controller),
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
  const _AddManualCardSheet({required this.controller});

  final WalletController controller;

  @override
  State<_AddManualCardSheet> createState() => _AddManualCardSheetState();
}

class _AddManualCardSheetState extends State<_AddManualCardSheet> {
  final _formKey = GlobalKey<FormState>();
  final _numberCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  final _scopeCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String? _selectedGroup;
  bool _saving = false;

  @override
  void dispose() {
    _numberCtrl.dispose();
    _pinCtrl.dispose();
    _balanceCtrl.dispose();
    _scopeCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final parsedBalance = _balanceCtrl.text.trim().isEmpty
        ? null
        : ZabkaHtmlParser.parseAmountToGrosze(_balanceCtrl.text);

    await widget.controller.addOrUpdateManualCard(
      cardNumber: _numberCtrl.text,
      pin: _pinCtrl.text,
      balanceGrosze: parsedBalance,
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
                'Dodaj kartę Żabka',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _numberCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Numer karty *',
                  hintText: 'np. 6012345678901234',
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
              TextFormField(
                controller: _scopeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Typ / promocja (opcjonalnie)',
                  hintText: 'np. 7Days, Milka, Uniwersalna',
                ),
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
                  hintText: 'np. z promocji Zappka',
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
