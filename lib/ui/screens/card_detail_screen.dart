import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/promo_product_catalog.dart';
import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
import '../../services/zabka_html_parser.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';
import 'checkout_screen.dart';
import 'product_catalog_screen.dart';
import 'webview_queue_screen.dart';

class CardDetailScreen extends StatelessWidget {
  const CardDetailScreen({
    super.key,
    required this.controller,
    required this.cardId,
  });

  final WalletController controller;
  final int cardId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final match = controller.cards.where((c) => c.id == cardId);
        if (match.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Szczegóły karty')),
            body: const Center(child: Text('Nie znaleziono karty.')),
          );
        }
        final card = match.first;
        final colors = AppColors.of(context);
        final color = ZabkaCardProfiles.colorFor(
          card.profileId,
          card.productScope,
          isVoucher: card.isVoucher,
        );

        return Scaffold(
          appBar: AppBar(
            backgroundColor: color,
            title: Text(card.displayType),
            actions: [
              IconButton(
                tooltip: 'Edytuj',
                icon: const Icon(Icons.edit),
                onPressed: () => _showEditDialog(context, card),
              ),
              PopupMenuButton<String>(
                onSelected: (action) async {
                  if (action == 'archive') {
                    await controller.setCardArchived(
                      card.id!,
                      !card.isArchived,
                    );
                    if (context.mounted) {
                      final noun = card.isVoucher ? 'bon' : 'kartę';
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            card.isArchived
                                ? 'Przywrócono $noun z archiwum.'
                                : 'Przeniesiono $noun do archiwum.',
                          ),
                        ),
                      );
                    }
                  } else if (action == 'delete') {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(
                          card.isVoucher
                              ? 'Usunąć bon na stałe?'
                              : 'Usunąć kartę na stałe?',
                        ),
                        content: const Text(
                          'Usuniętego wpisu nie da się przywrócić. Lepiej użyć archiwizacji.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Anuluj'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                            ),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Usuń na stałe'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await controller.permanentlyDeleteCard(card.id!);
                      if (context.mounted) Navigator.of(context).pop();
                    }
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(
                      card.isArchived
                          ? 'Przywróć z archiwum'
                          : 'Przenieś do archiwum',
                    ),
                  ),
                  if (card.isArchived)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Usuń trwale',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
            ],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
              // Barcode & quick checkout card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  card.formattedBalance,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: colors.accentText,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  card.isVoucher
                                      ? (card.isDepleted
                                          ? 'Bon wykorzystany'
                                          : 'Bon jednorazowy • bez PIN-u')
                                      : (card.balanceIsEstimated
                                          ? 'Saldo szacowane — odśwież po kasie'
                                          : 'Sprawdzono: ${AppFormatters.dateTime(card.lastCheckedAt)}'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: card.balanceIsEstimated
                                        ? colors.warningText
                                        : colors.mutedText,
                                    fontWeight: card.balanceIsEstimated
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (card.needsRefresh)
                            Chip(
                              label: Text(
                                'Do odświeżenia',
                                style: TextStyle(
                                  color: colors.warningText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              backgroundColor: colors.warningSurface,
                              avatar: Icon(
                                Icons.schedule,
                                size: 16,
                                color: colors.warningText,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Barcode MUST always sit on a pure white quiet-zone for scanners.
                      // Tap to open fullscreen high-contrast view.
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _openBarcodeFullscreen(context, card),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          child: BarcodeWidget(
                            barcode: Barcode.code128(),
                            data: card.cardNumber,
                            height: 84,
                            drawText: false,
                            color: Colors.black,
                            backgroundColor: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.copy, size: 16),
                            label: Text(
                              card.isVoucher
                                  ? 'Kod: ${card.formattedCardNumber}'
                                  : card.formattedCardNumber,
                            ),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: card.cardNumber),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    card.isVoucher
                                        ? 'Skopiowano kod bonu'
                                        : 'Skopiowano numer karty',
                                  ),
                                ),
                              );
                            },
                          ),
                          if (card.hasPin)
                            ActionChip(
                              avatar: const Icon(Icons.pin, size: 16),
                              label: Text('PIN: ${card.pin}'),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: card.pin),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Skopiowano PIN'),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CheckoutScreen(
                                      controller: controller,
                                      initialCards: [card],
                                      initialCardId: card.id,
                                      title: card.isVoucher
                                          ? 'Bon przy kasie'
                                          : 'Płatność przy kasie',
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.qr_code_2),
                              label: const Text('Tryb kasy'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: card.isVoucher
                                ? OutlinedButton.icon(
                                    onPressed: () => _openUrl(
                                      PromoProductCatalog.zabkaVouchersTermsUrl,
                                    ),
                                    icon: const Icon(Icons.gavel_outlined),
                                    label: const Text('Regulamin'),
                                  )
                                : OutlinedButton.icon(
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              WebViewQueueScreen.balanceRefresh(
                                            controller: controller,
                                            cards: [card],
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Odśwież saldo'),
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: card.isVoucher
                            ? TextButton.icon(
                                onPressed: () async {
                                  if (card.isDepleted) {
                                    final restoredValue = card.promoCatalog
                                            ?.defaultNominalGrosze ??
                                        1000;
                                    await controller.restoreCardCheckoutState(
                                      cardId: card.id!,
                                      previousBalanceGrosze: restoredValue,
                                      previousBalanceIsEstimated: false,
                                      previousNeedsRefresh: false,
                                      previousMarkedUsedAt: null,
                                      previousIsArchived: false,
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Przywrócono bon (${AppFormatters.grosze(restoredValue)}). Inną wartość ustawisz w edycji.',
                                          ),
                                        ),
                                      );
                                    }
                                  } else {
                                    await controller.markVoucherUsed(card.id!);
                                  }
                                },
                                icon: Icon(
                                  card.isDepleted
                                      ? Icons.restore
                                      : Icons.check_circle_outline,
                                ),
                                label: Text(
                                  card.isDepleted
                                      ? 'Przywróć jako aktywny'
                                      : 'Oznacz jako zużyty',
                                ),
                              )
                            : TextButton.icon(
                                onPressed: () => controller.toggleNeedsRefresh(
                                  card.id!,
                                  !card.needsRefresh,
                                ),
                                icon: Icon(
                                  card.needsRefresh
                                      ? Icons.check_circle_outline
                                      : Icons.point_of_sale,
                                ),
                                label: Text(
                                  card.needsRefresh
                                      ? 'Oznacz jako aktualną'
                                      : 'Oznacz do odświeżenia',
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Promo product catalog link
              if (card.promoCatalog != null) ...[
                Card(
                  color: colors.successSurface,
                  child: ListTile(
                    leading: Icon(
                      Icons.shopping_bag,
                      color: colors.accentText,
                    ),
                    title: Text(
                      'Dozwolone produkty (${PromoProductCatalog.productsFor(card.promoCatalog!).length})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      card.promoCatalog!.summarySubtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ProductCatalogScreen(
                            initialCatalog: card.promoCatalog,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Metadata & wallet links
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.isVoucher
                            ? 'Informacje o bonie'
                            : 'Informacje o karcie',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      _InfoRow('Rodzaj', card.cardKind.label),
                      _InfoRow(
                        card.isVoucher ? 'Promocja' : 'Typ / profil',
                        card.displayType,
                      ),
                      if (card.customGroup != null &&
                          card.customGroup!.isNotEmpty)
                        _InfoRow('Moja grupa', card.customGroup!),
                      _InfoRow(
                        'Ważność',
                        card.expiresAt != null
                            ? AppFormatters.date(card.expiresAt)
                            : (card.expiresAtRaw ?? 'Nieznana'),
                      ),
                      if (card.promoCodeValue != null &&
                          card.promoCodeValue!.isNotEmpty)
                        _InfoRow('Kod źródłowy', card.promoCodeValue!),
                      if (card.notes != null && card.notes!.isNotEmpty)
                        _InfoRow('Notatka', card.notes!),
                      if (card.details.isNotEmpty) ...[
                        const Divider(height: 20),
                        for (final entry in card.details)
                          _InfoRow(entry.label, entry.value),
                      ],
                      if (card.walletGoogleUrl != null ||
                          card.walletShareUrl != null ||
                          (!card.isVoucher &&
                              card.promoCatalog?.termsUrl != null)) ...[
                        const Divider(height: 20),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (card.walletGoogleUrl != null &&
                                card.walletGoogleUrl!.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _openUrl(card.walletGoogleUrl!),
                                icon: const Icon(Icons.wallet),
                                label: const Text('Google Wallet'),
                              ),
                            if (card.walletShareUrl != null &&
                                card.walletShareUrl!.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _openUrl(card.walletShareUrl!),
                                icon: const Icon(Icons.open_in_new),
                                label: const Text('Link karty'),
                              ),
                            if (!card.isVoucher &&
                                card.promoCatalog?.termsUrl != null)
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _openUrl(card.promoCatalog!.termsUrl!),
                                icon: const Icon(Icons.gavel_outlined),
                                label: const Text('Regulamin akcji'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Voucher redemption rules OR transaction history parsed from `events`
              if (card.isVoucher)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Zasady realizacji bonu',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          PromoProductCatalog.displayVoucherRedeemRules(
                            card.redeemInstruction,
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.mutedText,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => _openUrl(
                            PromoProductCatalog.zabkaVouchersTermsUrl,
                          ),
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('Regulamin bonów towarowych Żabka'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Historia operacji',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const Spacer(),
                            Text(
                              '${card.events.length}',
                              style: TextStyle(
                                color: colors.mutedText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (card.events.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'Brak historii. Kliknij „Odśwież saldo”, aby pobrać dane z zabka.pl.',
                              style: TextStyle(color: colors.mutedText),
                            ),
                          )
                        else
                          for (var i = 0; i < card.events.length; i++) ...[
                            if (i > 0) const Divider(height: 16),
                            _EventRow(event: card.events[i]),
                          ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _openBarcodeFullscreen(BuildContext context, GiftCard card) {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.white,
        child: SafeArea(
          child: InkWell(
            onTap: () => Navigator.of(ctx).pop(),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${card.displayType} • ${card.formattedBalance}',
                          style: const TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Zamknij powiększenie',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close, color: Colors.black87),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 20,
                    ),
                    child: BarcodeWidget(
                      barcode: Barcode.code128(),
                      data: card.cardNumber,
                      height: 170,
                      drawText: false,
                      color: Colors.black,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    card.formattedCardNumber,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                      color: Colors.black87,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F6F2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        card.isVoucher
                            ? 'KOD: ${card.formattedCardNumber}'
                            : 'PIN: ${card.pin.split('').join(' ')}',
                        style: TextStyle(
                          fontSize: card.isVoucher ? 30 : 32,
                          fontWeight: FontWeight.w900,
                          fontFamily: card.isVoucher ? 'monospace' : null,
                          letterSpacing: card.isVoucher ? 3.5 : 3,
                          color: const Color(0xFF004D28),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    'Dotknij dowolne miejsce, aby wrócić',
                    style: TextStyle(color: Colors.black45, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showEditDialog(BuildContext context, GiftCard card) async {
    final result = await showDialog<
        ({
          String pin,
          String scope,
          String? group,
          String notes,
          int? balanceGrosze,
          bool balanceChanged,
          DateTime? expiresAt,
          bool expiryChanged,
          bool clearExpiresAt,
        })>(
      context: context,
      builder: (_) => _EditCardDialog(
        card: card,
        groupNames: controller.groups.map((g) => g.name).toList(),
        voucherPresets: controller.knownVoucherPromotions,
      ),
    );

    if (result != null) {
      await controller.updateCardDetails(
        cardId: card.id!,
        pin: !card.isVoucher && result.pin.length == 4 ? result.pin : null,
        productScope: result.scope,
        customGroup: result.group,
        clearCustomGroup: result.group == null,
        notes: result.notes,
        clearNotes: result.notes.isEmpty,
        balanceGrosze: result.balanceChanged ? result.balanceGrosze : null,
        balanceIsEstimated:
            result.balanceChanged && result.balanceGrosze != null
                ? false
                : null,
        expiresAt: result.expiryChanged ? result.expiresAt : null,
        clearExpiresAt: result.clearExpiresAt,
        clearExpiresAtRaw:
            result.clearExpiresAt || (result.expiryChanged && result.expiresAt != null),
      );
    }
  }
}

class _EditCardDialog extends StatefulWidget {
  const _EditCardDialog({
    required this.card,
    required this.groupNames,
    required this.voucherPresets,
  });

  final GiftCard card;
  final List<String> groupNames;
  final List<String> voucherPresets;

  @override
  State<_EditCardDialog> createState() => _EditCardDialogState();
}

class _EditCardDialogState extends State<_EditCardDialog> {
  late final TextEditingController _pinCtrl;
  late final TextEditingController _scopeCtrl;
  late final TextEditingController _balanceCtrl;
  late final TextEditingController _expiryCtrl;
  late final TextEditingController _notesCtrl;
  late final String _initialBalanceText;
  late final String _initialExpiryText;
  DateTime? _selectedExpiry;
  String? _selectedGroup;

  @override
  void initState() {
    super.initState();
    _pinCtrl = TextEditingController(text: widget.card.pin);
    _scopeCtrl = TextEditingController(text: widget.card.productScope ?? '');
    _initialBalanceText = widget.card.balanceGrosze != null
        ? '${widget.card.balanceGrosze! ~/ 100},${(widget.card.balanceGrosze! % 100).toString().padLeft(2, '0')}'
        : '';
    _balanceCtrl = TextEditingController(text: _initialBalanceText);
    _selectedExpiry = widget.card.expiresAt;
    _initialExpiryText = widget.card.expiresAt != null
        ? AppFormatters.date(widget.card.expiresAt)
        : (widget.card.expiresAtRaw ?? '');
    _expiryCtrl = TextEditingController(text: _initialExpiryText);
    _notesCtrl = TextEditingController(text: widget.card.notes ?? '');
    _selectedGroup = widget.groupNames.contains(widget.card.customGroup)
        ? widget.card.customGroup
        : null;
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

  @override
  void dispose() {
    _pinCtrl.dispose();
    _scopeCtrl.dispose();
    _balanceCtrl.dispose();
    _expiryCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isVoucher = widget.card.isVoucher;
    final presets = isVoucher
        ? widget.voucherPresets
        : const ['Mikołaj / Mondelez', '7Days', 'Milka / Gaming', 'Uniwersalna'];

    return AlertDialog(
      title: Text(isVoucher ? 'Edytuj bon' : 'Edytuj kartę'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isVoucher) ...[
              TextField(
                controller: _pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 4,
                decoration: const InputDecoration(
                  labelText: 'PIN (4 cyfry)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _scopeCtrl,
              decoration: InputDecoration(
                labelText: isVoucher ? 'Promocja / nazwa bonu' : 'Etykieta / promocja',
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final preset in presets)
                  ActionChip(
                    label: Text(preset, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _scopeCtrl.text = preset),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _balanceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: isVoucher ? 'Wartość bonu' : 'Saldo',
                      suffixText: 'zł',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _expiryCtrl,
                    decoration: InputDecoration(
                      labelText: isVoucher ? 'Ważny do' : 'Ważna do',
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
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              initialValue: _selectedGroup,
              decoration: const InputDecoration(labelText: 'Moja grupa'),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Bez grupy'),
                ),
                ...widget.groupNames.map(
                  (name) => DropdownMenuItem<String?>(
                    value: name,
                    child: Text(name),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _selectedGroup = v),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Notatka'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            final balanceText = _balanceCtrl.text.trim();
            final expiryText = _expiryCtrl.text.trim();
            final balanceChanged = balanceText != _initialBalanceText;
            final expiryChanged = expiryText != _initialExpiryText;
            final parsedBalance = balanceText.isNotEmpty
                ? ZabkaHtmlParser.parseAmountToGrosze(balanceText)
                : null;
            final parsedExpiry = expiryText.isNotEmpty
                ? (ZabkaHtmlParser.parseFlexibleDate(expiryText) ??
                    _selectedExpiry)
                : null;
            Navigator.of(context).pop((
              pin: _pinCtrl.text.trim(),
              scope: _scopeCtrl.text.trim(),
              group: _selectedGroup,
              notes: _notesCtrl.text.trim(),
              balanceGrosze: parsedBalance,
              balanceChanged: balanceChanged && parsedBalance != null,
              expiresAt: parsedExpiry,
              expiryChanged: expiryChanged,
              clearExpiresAt: expiryChanged && expiryText.isEmpty,
            ));
          },
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.of(context).mutedText,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final CardOperationEvent event;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final amountColor =
        event.isPositive ? colors.accentText : colors.dangerText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (event.date.isNotEmpty)
                    Text(
                      event.date,
                      style: TextStyle(fontSize: 12, color: colors.mutedText),
                    ),
                ],
              ),
            ),
            if (event.amountText.isNotEmpty)
              Text(
                event.amountText,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: amountColor,
                ),
              ),
          ],
        ),
        if (event.details.isNotEmpty) ...[
          const SizedBox(height: 4),
          for (final line in event.details)
            Text(
              '• $line',
              style: TextStyle(fontSize: 12, color: colors.mutedText),
            ),
        ],
      ],
    );
  }
}
