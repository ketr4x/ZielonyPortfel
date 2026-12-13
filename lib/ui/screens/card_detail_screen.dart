import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/promo_product_catalog.dart';
import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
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
        final color =
            ZabkaCardProfiles.colorFor(card.profileId, card.productScope);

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
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            card.isArchived
                                ? 'Przywrócono kartę z archiwum.'
                                : 'Przeniesiono kartę do archiwum.',
                          ),
                        ),
                      );
                    }
                  } else if (action == 'delete') {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Trwale usunąć kartę?'),
                        content: const Text(
                          'Ta operacja bezpowrotnie usunie kartę z bazy danych. Zalecamy archiwizację zamiast usuwania.',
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
                            child: const Text('Usuń trwale'),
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
                                  card.balanceIsEstimated
                                      ? 'Saldo szacowane (do potwierdzenia na zabka.pl)'
                                      : 'Sprawdzono: ${AppFormatters.dateTime(card.lastCheckedAt)}',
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
                      // Barcode MUST always sit on a pure white quiet-zone for scanners
                      Container(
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
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.copy, size: 16),
                            label: Text(card.formattedCardNumber),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: card.cardNumber),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Skopiowano numer karty'),
                                ),
                              );
                            },
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.pin, size: 16),
                            label: Text('PIN: ${card.pin}'),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: card.pin));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Skopiowano PIN')),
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
                                      title: 'Płatność przy kasie',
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
                            child: OutlinedButton.icon(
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
                        child: TextButton.icon(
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
                                ? 'Usuń flagę „Do odświeżenia”'
                                : 'Oznacz jako użyta przy kasie (do odświeżenia)',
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
                      card.promoCatalog ==
                              PromoCatalogId.milkaNussbeisserGaming
                          ? 'Słodycze Milka, Nussbeisser, Oreo, Prince Polo, Delicje + Steam, PS Store, Xbox, Nintendo, Roblox, Epic, Google Play, LoL'
                          : 'Rogale 7Days + Allegro, Amazon, Netflix, Zalando, Empik, Apple, Modivo, Multikino, Douglas, Sportano, FlixBus, PS Store, Xbox, Nintendo, Roblox, Epic, Google Play, LoL (bez Steam)',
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
                        'Informacje o karcie',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      _InfoRow('Typ / profil', card.displayType),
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
                          card.walletShareUrl != null) ...[
                        const Divider(height: 20),
                        Wrap(
                          spacing: 8,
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
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Transaction history parsed from `events`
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
                            'Brak pobranej historii. Kliknij „Odśwież saldo”, aby pobrać aktualne saldo i operacje z zabka.pl.',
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

  Future<void> _showEditDialog(BuildContext context, GiftCard card) async {
    final result = await showDialog<
        ({String pin, String scope, String? group, String notes})>(
      context: context,
      builder: (_) => _EditCardDialog(
        card: card,
        groupNames: controller.groups.map((g) => g.name).toList(),
      ),
    );

    if (result != null) {
      await controller.updateCardDetails(
        cardId: card.id!,
        pin: result.pin.length == 4 ? result.pin : null,
        productScope: result.scope,
        customGroup: result.group,
        clearCustomGroup: result.group == null,
        notes: result.notes,
        clearNotes: result.notes.isEmpty,
      );
    }
  }
}

class _EditCardDialog extends StatefulWidget {
  const _EditCardDialog({required this.card, required this.groupNames});

  final GiftCard card;
  final List<String> groupNames;

  @override
  State<_EditCardDialog> createState() => _EditCardDialogState();
}

class _EditCardDialogState extends State<_EditCardDialog> {
  late final TextEditingController _pinCtrl;
  late final TextEditingController _scopeCtrl;
  late final TextEditingController _notesCtrl;
  String? _selectedGroup;

  @override
  void initState() {
    super.initState();
    _pinCtrl = TextEditingController(text: widget.card.pin);
    _scopeCtrl = TextEditingController(text: widget.card.productScope ?? '');
    _notesCtrl = TextEditingController(text: widget.card.notes ?? '');
    _selectedGroup = widget.groupNames.contains(widget.card.customGroup)
        ? widget.card.customGroup
        : null;
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _scopeCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edytuj kartę'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
            TextField(
              controller: _scopeCtrl,
              decoration: const InputDecoration(
                labelText: 'Etykieta / promocja',
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final preset in const ['7Days', 'Milka / Gaming', 'Uniwersalna'])
                  ActionChip(
                    label: Text(preset, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _scopeCtrl.text = preset),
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
            Navigator.of(context).pop((
              pin: _pinCtrl.text.trim(),
              scope: _scopeCtrl.text.trim(),
              group: _selectedGroup,
              notes: _notesCtrl.text.trim(),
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
