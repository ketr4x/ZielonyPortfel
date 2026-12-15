import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/promo_product_catalog.dart';
import '../../services/voucher_text_parser.dart';
import '../../services/zabka_html_parser.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';

Future<void> showAddVoucherSheet(
  BuildContext context,
  WalletController controller, {
  String? initialPromotion,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _AddVoucherSheet(
      controller: controller,
      initialPromotion: initialPromotion,
    ),
  );
}

class _AddVoucherSheet extends StatefulWidget {
  const _AddVoucherSheet({
    required this.controller,
    this.initialPromotion,
  });

  final WalletController controller;
  final String? initialPromotion;

  @override
  State<_AddVoucherSheet> createState() => _AddVoucherSheetState();
}

class _AddVoucherSheetState extends State<_AddVoucherSheet> {
  final _codesCtrl = TextEditingController();
  final _promotionCtrl = TextEditingController();
  final _valueCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  DateTime? _selectedExpiry;
  String? _selectedGroup;
  bool _saving = false;
  bool _customPromoMode = false;

  @override
  void initState() {
    super.initState();
    final initialPromo =
        widget.initialPromotion ?? PromoCatalogId.pepsiGrajOSzame.title;
    _applyPromotionPreset(initialPromo);
  }

  @override
  void dispose() {
    _codesCtrl.dispose();
    _promotionCtrl.dispose();
    _valueCtrl.dispose();
    _expiryCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _applyPromotionPreset(String promotionName) {
    _customPromoMode = false;
    _promotionCtrl.text = promotionName;
    final catalog =
        PromoProductCatalog.resolveVoucherPromotionByName(promotionName);
    if (catalog != null) {
      if (catalog.defaultNominalGrosze != null && _valueCtrl.text.isEmpty) {
        final zl = catalog.defaultNominalGrosze! ~/ 100;
        final gr = catalog.defaultNominalGrosze! % 100;
        _valueCtrl.text =
            gr == 0 ? '$zl,00' : '$zl,${gr.toString().padLeft(2, '0')}';
      }
      if (catalog.defaultExpiryRaw != null && _expiryCtrl.text.isEmpty) {
        final parsed =
            ZabkaHtmlParser.parseFlexibleDate(catalog.defaultExpiryRaw);
        if (parsed != null) {
          _selectedExpiry = parsed;
          _expiryCtrl.text = AppFormatters.date(parsed);
        }
      }
    }
  }

  ParsedVoucherInput get _parsed => VoucherTextParser.parse(_codesCtrl.text);

  void _applyParsedEmailMetadata() {
    final parsed = _parsed;
    HapticFeedback.selectionClick();
    setState(() {
      if (parsed.codes.isNotEmpty) {
        _codesCtrl.text = parsed.codes.join('\n');
      }
      if (parsed.detectedPromotion != null) {
        _customPromoMode = false;
        _promotionCtrl.text = parsed.detectedPromotion!;
      }
      if (parsed.valueGrosze != null) {
        final zl = parsed.valueGrosze! ~/ 100;
        final gr = parsed.valueGrosze! % 100;
        _valueCtrl.text = '$zl,${gr.toString().padLeft(2, '0')}';
      }
      if (parsed.expiresAt != null) {
        _selectedExpiry = parsed.expiresAt;
        _expiryCtrl.text = AppFormatters.date(parsed.expiresAt);
      }
    });
  }

  Future<void> _pickExpiryDate() async {
    final now = DateTime.now();
    final initial = _selectedExpiry ?? now.add(const Duration(days: 180));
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

  Future<void> _openTermsUrl() async {
    final uri = Uri.parse(PromoProductCatalog.zabkaVouchersTermsUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _submit() async {
    final parsed = _parsed;
    if (parsed.codes.isEmpty) return;

    setState(() => _saving = true);

    final effectivePromo = _promotionCtrl.text.trim().isNotEmpty
        ? _promotionCtrl.text.trim()
        : (parsed.detectedPromotion ?? 'Bon rabatowy Żabka');

    final effectiveValue = _valueCtrl.text.trim().isNotEmpty
        ? ZabkaHtmlParser.parseAmountToGrosze(_valueCtrl.text)
        : parsed.valueGrosze;

    final effectiveExpiry = _expiryCtrl.text.trim().isNotEmpty
        ? (ZabkaHtmlParser.parseFlexibleDate(_expiryCtrl.text) ??
            _selectedExpiry)
        : parsed.expiresAt;

    final res = await widget.controller.addVouchersBatch(
      codes: parsed.codes,
      promotionName: effectivePromo,
      valueGrosze: effectiveValue,
      expiresAt: effectiveExpiry,
      customGroup: _selectedGroup,
      notes: _notesCtrl.text,
    );

    if (!mounted) return;
    Navigator.of(context).pop();

    final parts = <String>[];
    if (res.added > 0) parts.add('dodano ${res.added}');
    if (res.updated > 0) parts.add('zaktualizowano ${res.updated}');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          parts.isNotEmpty
              ? 'Zapisano bony ($effectivePromo): ${parts.join(', ')}.'
              : 'Nie dodano nowych bonów.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final groups = widget.controller.groups;
    final knownPromotions = widget.controller.knownVoucherPromotions;
    final parsed = _parsed;
    final detectedCount = parsed.codes.length;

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
            Row(
              children: [
                const Icon(Icons.local_offer, color: Color(0xFF004B93)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dodaj bon rabatowy',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Wpisz kod, listę kodów albo wklej treść e-maila z nagrodą.',
              style: TextStyle(fontSize: 12.5, color: colors.mutedText),
            ),
            const SizedBox(height: 12),

            // Promotion preset chips + custom promotion option
            const Text(
              'Promocja',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final promo in knownPromotions)
                  ChoiceChip(
                    label: Text(promo),
                    selected: !_customPromoMode &&
                        _promotionCtrl.text.trim().toLowerCase() ==
                            promo.toLowerCase(),
                    onSelected: (_) {
                      final alreadySelected = !_customPromoMode &&
                          _promotionCtrl.text.trim().toLowerCase() ==
                              promo.toLowerCase();
                      if (alreadySelected) return;
                      HapticFeedback.selectionClick();
                      setState(() {
                        _valueCtrl.clear();
                        _expiryCtrl.clear();
                        _selectedExpiry = null;
                        _applyPromotionPreset(promo);
                      });
                    },
                  ),
                ChoiceChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('Inna promocja'),
                  selected: _customPromoMode,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _customPromoMode = true;
                      _promotionCtrl.clear();
                      _valueCtrl.clear();
                      _expiryCtrl.clear();
                      _selectedExpiry = null;
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _promotionCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Nazwa promocji *',
                hintText: 'np. Pepsi Graj o Szamę, Loteria Lay\'s...',
              ),
            ),
            const SizedBox(height: 12),

            // Voucher code(s) or pasted email
            TextField(
              controller: _codesCtrl,
              maxLines: 4,
              minLines: 2,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Kod bonu lub treść e-maila *',
                hintText: 'np. 640IIC57, AB12CD34',
                helperText: 'Wiele kodów: nowa linia, przecinek lub spacja',
                alignLabelWithHint: true,
                suffixIcon: IconButton(
                  tooltip: 'Wklej ze schowka',
                  icon: const Icon(Icons.content_paste, size: 18),
                  onPressed: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final raw = clip?.text?.trim() ?? '';
                    if (raw.isEmpty || !mounted) return;
                    setState(() => _codesCtrl.text = raw);
                    if (_parsed.looksLikeStructuredMessage &&
                        _parsed.hasMetadata) {
                      _applyParsedEmailMetadata();
                    }
                  },
                ),
              ),
            ),
            if (parsed.looksLikeStructuredMessage && parsed.hasMetadata) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.successSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.auto_fix_high,
                      size: 18,
                      color: colors.successText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Wykryto z e-maila: ${[
                          if (parsed.codes.isNotEmpty)
                            parsed.codes.join(', '),
                          if (parsed.valueGrosze != null)
                            AppFormatters.grosze(parsed.valueGrosze!),
                          if (parsed.expiresAt != null)
                            'do ${AppFormatters.date(parsed.expiresAt)}',
                        ].join(' • ')}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.successText,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _applyParsedEmailMetadata,
                      child: const Text('Uzupełnij'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            // Value & Expiry row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _valueCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Wartość bonu',
                      hintText: 'np. 10,00',
                      suffixText: 'zł',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _expiryCtrl,
                    decoration: InputDecoration(
                      labelText: 'Ważny do',
                      hintText: 'DD.MM.RRRR',
                      suffixIcon: IconButton(
                        tooltip: 'Wybierz datę',
                        icon: const Icon(Icons.calendar_today, size: 18),
                        onPressed: _pickExpiryDate,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [5, 10, 15, 20, 50].map((zl) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('$zl zł'),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _valueCtrl.text = '$zl,00');
                      },
                    ),
                  );
                }).toList(),
              ),
            ),

            if (groups.isNotEmpty) ...[
              const SizedBox(height: 10),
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
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Notatka (opcjonalnie)',
                hintText: 'np. pizza, zapiekanka, tost, frytki',
              ),
            ),
            const SizedBox(height: 10),

            // Rules note + clickable link to official Żabka terms
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.subtleSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 17, color: colors.mutedText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Jednorazowy, bez reszty. Nie działa w Żabka Nano.',
                      style: TextStyle(fontSize: 11.5, color: colors.mutedText),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: _openTermsUrl,
                    child: const Text(
                      'Regulamin',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed: (_saving || detectedCount == 0) ? null : _submit,
              icon: const Icon(Icons.save),
              label: Text(
                _saving
                    ? 'Zapisywanie...'
                    : (detectedCount <= 1
                        ? 'Zapisz bon'
                        : 'Zapisz bony ($detectedCount)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
