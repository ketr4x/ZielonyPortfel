import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
import '../../services/card_optimizer.dart';
import '../../services/native_bridge.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';
import 'card_detail_screen.dart';
import 'payment_planner_screen.dart';
import 'product_catalog_screen.dart';
import 'webview_queue_screen.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.controller,
    this.initialCards,
    this.initialCardId,
    this.title,
    this.plannedSteps,
    this.isActiveTab = true,
  });

  final WalletController controller;

  /// Optional custom deck (e.g., when paying with a specific group or card).
  /// When null, dynamically follows active cards from [controller].
  final List<GiftCard>? initialCards;
  final int? initialCardId;
  final String? title;
  final List<CardSpendStep>? plannedSteps;
  final bool isActiveTab;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late PageController _pageController;
  int _currentIndex = 0;
  List<int>? _fixedDeckIds;

  @override
  void initState() {
    super.initState();
    if (widget.initialCards != null) {
      _fixedDeckIds = widget.initialCards!
          .where((c) => c.id != null)
          .map((c) => c.id!)
          .toList();
    }
    final deck = _resolveDeck();
    if (widget.initialCardId != null) {
      final idx = deck.indexWhere((c) => c.id == widget.initialCardId);
      if (idx >= 0) _currentIndex = idx;
    }
    _pageController = PageController(initialPage: _currentIndex);
    _syncScreenMode();
  }

  @override
  void didUpdateWidget(covariant CheckoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActiveTab != widget.isActiveTab) {
      _syncScreenMode();
    }
  }

  void _syncScreenMode() {
    NativeBridge.setCheckoutScreenMode(
      enabled: widget.isActiveTab,
      maxBrightness: widget.controller.settings.checkoutMaxBrightness,
    );
  }

  @override
  void dispose() {
    NativeBridge.setCheckoutScreenMode(enabled: false, maxBrightness: false);
    _pageController.dispose();
    super.dispose();
  }

  List<GiftCard> _resolveDeck() {
    if (_fixedDeckIds != null) {
      final byId = {for (final c in widget.controller.cards) c.id: c};
      return _fixedDeckIds!
          .map((id) => byId[id])
          .whereType<GiftCard>()
          .toList();
    }
    return widget.controller.activeCards;
  }

  Future<void> _markUsedAndAdvance(GiftCard card, int deckLength) async {
    if (card.id == null) return;
    await widget.controller.markCardUsedAtCheckout(card.id!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Oznaczono jako użyta — dodano do kolejki odświeżania salda.'),
        duration: Duration(seconds: 2),
      ),
    );
    if (_currentIndex + 1 < deckLength) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _copyText(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Skopiowano $label'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final deck = _resolveDeck();
        if (deck.isEmpty) {
          final colors = AppColors.of(context);
          return Scaffold(
            appBar: AppBar(title: Text(widget.title ?? 'Tryb kasy')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.qr_code_2, size: 64, color: colors.mutedText),
                    const SizedBox(height: 12),
                    const Text(
                      'Brak aktywnych kart do pokazania przy kasie',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Dodaj kartę ręcznie albo aktywuj kody z zakładki „Kody”.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.mutedText),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final safeIndex = _currentIndex.clamp(0, deck.length - 1);
        final activeCard = deck[safeIndex];
        final color = ZabkaCardProfiles.colorFor(
          activeCard.profileId,
          activeCard.productScope,
        );

        return Scaffold(
          backgroundColor: const Color(0xFF101814),
          appBar: AppBar(
            backgroundColor: color,
            title: Text(
              widget.title ?? 'Kasa (${safeIndex + 1}/${deck.length})',
            ),
            actions: [
              if (widget.title != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      '${safeIndex + 1}/${deck.length}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'Dobierz karty na kwotę',
                icon: const Icon(Icons.calculate_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PaymentPlannerScreen(
                        controller: widget.controller,
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: 'Produkty dozwolone na tej karcie',
                icon: const Icon(Icons.shopping_bag_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ProductCatalogScreen(
                        initialCatalog: activeCard.promoCatalog,
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: 'Szczegóły karty',
                icon: const Icon(Icons.info_outline),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CardDetailScreen(
                        controller: widget.controller,
                        cardId: activeCard.id!,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: deck.length,
                    onPageChanged: (index) =>
                        setState(() => _currentIndex = index),
                    itemBuilder: (context, index) {
                      final card = deck[index];
                      final step = (widget.plannedSteps != null &&
                              index < widget.plannedSteps!.length)
                          ? widget.plannedSteps![index]
                          : null;
                      return _CheckoutCardPage(
                        card: card,
                        plannedStep: step,
                        stepIndex: step != null ? index + 1 : null,
                        totalSteps: widget.plannedSteps?.length,
                        onCopyNumber: () =>
                            _copyText(card.cardNumber, 'numer karty'),
                        onCopyPin: () => _copyText(card.pin, 'PIN'),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    children: [
                      if (deck.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton.filledTonal(
                                onPressed: safeIndex > 0
                                    ? () => _pageController.previousPage(
                                          duration:
                                              const Duration(milliseconds: 220),
                                          curve: Curves.easeOut,
                                        )
                                    : null,
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                child: Text(
                                  'Przesuń, aby zmienić kartę (${safeIndex + 1}/${deck.length})',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              IconButton.filledTonal(
                                onPressed: safeIndex < deck.length - 1
                                    ? () => _pageController.nextPage(
                                          duration:
                                              const Duration(milliseconds: 220),
                                          curve: Curves.easeOut,
                                        )
                                    : null,
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white38),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                              ),
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        WebViewQueueScreen.balanceRefresh(
                                      controller: widget.controller,
                                      cards: [activeCard],
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.refresh),
                              label: const Text('Sprawdź saldo'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: activeCard.needsRefresh
                                    ? Colors.amber.shade700
                                    : const Color(0xFF00A859),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                              ),
                              onPressed: () =>
                                  _markUsedAndAdvance(activeCard, deck.length),
                              icon: Icon(
                                activeCard.needsRefresh
                                    ? Icons.check_circle
                                    : Icons.point_of_sale,
                              ),
                              label: Text(
                                activeCard.needsRefresh
                                    ? 'Użyta (do odświeżenia)'
                                    : 'Użyto przy kasie',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CheckoutCardPage extends StatelessWidget {
  const _CheckoutCardPage({
    required this.card,
    this.plannedStep,
    this.stepIndex,
    this.totalSteps,
    required this.onCopyNumber,
    required this.onCopyPin,
  });

  final GiftCard card;
  final CardSpendStep? plannedStep;
  final int? stepIndex;
  final int? totalSteps;
  final VoidCallback onCopyNumber;
  final VoidCallback onCopyPin;

  @override
  Widget build(BuildContext context) {
    final accent = ZabkaCardProfiles.colorFor(card.profileId, card.productScope);
    final icon = ZabkaCardProfiles.iconFor(card.profileId, card.productScope);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (plannedStep != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: plannedStep!.willZeroOut
                    ? const Color(0xFF00A859)
                    : const Color(0xFF1E3A2F),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    stepIndex == 2 ? Icons.looks_two : Icons.looks_one,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Karta $stepIndex/$totalSteps: pobierze ${AppFormatters.grosze(plannedStep!.amountUsedGrosze)} '
                      '${plannedStep!.willZeroOut ? '→ ZEJŚCIE DO 0,00 ZŁ!' : '→ zostanie ${AppFormatters.grosze(plannedStep!.remainingAfterGrosze)}'}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          // High-contrast barcode card on pure white for reliable laser/camera scanning.
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 18, color: accent),
                          const SizedBox(width: 6),
                          Text(
                            card.displayType,
                            style: TextStyle(
                              color: accent,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      card.formattedBalance,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: card.isDepleted
                            ? Colors.red.shade700
                            : const Color(0xFF006837),
                      ),
                    ),
                  ],
                ),
                if (card.customGroup != null &&
                    card.customGroup!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Grupa: ${card.customGroup}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black54,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                // Pure white quiet zone around CODE128 barcode
                Container(
                  color: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  child: BarcodeWidget(
                    barcode: Barcode.code128(),
                    data: card.cardNumber,
                    height: 112,
                    drawText: false,
                    color: Colors.black,
                    backgroundColor: Colors.white,
                    errorBuilder: (_, error) => Text(
                      'Nie można wygenerować kodu: $error',
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: onCopyNumber,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          card.formattedCardNumber,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.copy, size: 16, color: Colors.black45),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 26),
                InkWell(
                  onTap: onCopyPin,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F6F2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF006837).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'PIN DO KASY',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                            color: Colors.black54,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              card.pin.split('').join(' '),
                              style: const TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 4,
                                color: Color(0xFF004D28),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.copy,
                              size: 20,
                              color: Colors.black45,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      card.expiresAt != null
                          ? 'Ważna do: ${AppFormatters.date(card.expiresAt)}'
                          : (card.expiresAtRaw != null
                              ? 'Ważna do: ${card.expiresAtRaw}'
                              : 'Ważność: nieznana'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: card.isExpiringSoon || card.isExpired
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: card.isExpired
                            ? Colors.red.shade700
                            : (card.isExpiringSoon
                                ? Colors.orange.shade800
                                : Colors.black54),
                      ),
                    ),
                    Text(
                      'Sprawdzono: ${AppFormatters.date(card.lastCheckedAt, fallback: 'brak')}',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black45),
                    ),
                  ],
                ),
                if (card.notes != null && card.notes!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      card.notes!,
                      style:
                          const TextStyle(fontSize: 13, color: Colors.black87),
                    ),
                  ),
                ],
                if (card.redeemInstruction != null &&
                    card.redeemInstruction!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    card.redeemInstruction!,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
