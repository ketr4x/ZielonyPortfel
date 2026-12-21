import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/promo_product_catalog.dart';
import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
import '../../services/card_optimizer.dart';
import '../../services/native_bridge.dart';
import '../../services/zabka_html_parser.dart';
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
  final Set<int> _markedStepIndices = {};
  bool? _lastMaxBrightness;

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
    widget.controller.addListener(_onControllerChanged);
    _syncScreenMode();
  }

  @override
  void didUpdateWidget(covariant CheckoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.isActiveTab != widget.isActiveTab ||
        oldWidget.controller != widget.controller) {
      _syncScreenMode();
    }
  }

  void _onControllerChanged() {
    final maxBrightness = widget.controller.settings.checkoutMaxBrightness;
    if (_lastMaxBrightness != maxBrightness) {
      _syncScreenMode();
    }
  }

  void _syncScreenMode() {
    final maxBrightness = widget.controller.settings.checkoutMaxBrightness;
    _lastMaxBrightness = maxBrightness;
    NativeBridge.syncCheckoutScreenToken(
      token: this,
      enabled: widget.isActiveTab,
      maxBrightness: maxBrightness,
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    NativeBridge.syncCheckoutScreenToken(
      token: this,
      enabled: false,
      maxBrightness: false,
    );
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

  void _handlePageChanged(int newIndex) {
    final prevTx = (widget.plannedSteps != null &&
            _currentIndex < widget.plannedSteps!.length)
        ? widget.plannedSteps![_currentIndex].transactionIndex
        : null;
    final nextTx = (widget.plannedSteps != null &&
            newIndex < widget.plannedSteps!.length)
        ? widget.plannedSteps![newIndex].transactionIndex
        : null;

    if (prevTx != null && nextTx != null && prevTx != nextTx) {
      // Stronger haptic cue when crossing into a new receipt / transaction!
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    setState(() => _currentIndex = newIndex);
  }

  void _advanceAfterMark({
    required GiftCard card,
    required int stepIndex,
    required CardSpendStep? plannedStep,
  }) {
    final nextDeck = _resolveDeck();
    final stillAtIndex =
        stepIndex < nextDeck.length && nextDeck[stepIndex].id == card.id;

    if (plannedStep != null || stillAtIndex) {
      setState(() => _markedStepIndices.add(stepIndex));
      if (stepIndex + 1 < nextDeck.length) {
        _pageController.nextPage(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }

    // Card was removed from the dynamic active deck (e.g. voucher or 0,00 zł card):
    // the next card has already shifted into `stepIndex`, so do NOT skip it!
    if (nextDeck.isNotEmpty) {
      final clamped = stepIndex.clamp(0, nextDeck.length - 1);
      if (_currentIndex != clamped) {
        setState(() => _currentIndex = clamped);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pageController.hasClients) {
            _pageController.jumpToPage(clamped);
          }
        });
      }
    }
  }

  Future<void> _markUsedAndAdvance(
    GiftCard card,
    int stepIndex,
    int deckLength,
    CardSpendStep? plannedStep,
  ) async {
    if (card.id == null) return;

    if (card.isVoucher) {
      HapticFeedback.mediumImpact();
      final prevBalance = card.balanceGrosze;
      final prevEstimated = card.balanceIsEstimated;
      final prevNeedsRefresh = card.needsRefresh;
      final prevMarkedUsedAt = card.markedUsedAt;
      final prevIsArchived = card.isArchived;

      await widget.controller.markVoucherUsed(card.id!);
      if (!mounted) return;
      _advanceAfterMark(
        card: card,
        stepIndex: stepIndex,
        plannedStep: plannedStep,
      );

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Oznaczono bon jako zużyty (0,00 zł).'),
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: 'Cofnij',
              onPressed: () {
                widget.controller.restoreCardCheckoutState(
                  cardId: card.id!,
                  previousBalanceGrosze: prevBalance,
                  previousBalanceIsEstimated: prevEstimated,
                  previousNeedsRefresh: prevNeedsRefresh,
                  previousMarkedUsedAt: prevMarkedUsedAt,
                  previousIsArchived: prevIsArchived,
                );
                if (mounted) {
                  setState(() => _markedStepIndices.remove(stepIndex));
                }
              },
            ),
          ),
        );
      return;
    }

    int? estimatedRemaining;
    if (plannedStep != null) {
      estimatedRemaining = plannedStep.remainingAfterGrosze;
    } else if (card.balanceGrosze != null && card.balanceGrosze! > 0) {
      final choice = await _showManualSpendEstimateSheet(card);
      if (choice == null || !mounted) return;
      estimatedRemaining = choice.estimatedRemainingGrosze;
    }

    HapticFeedback.mediumImpact();

    final prevBalance = card.balanceGrosze;
    final prevEstimated = card.balanceIsEstimated;
    final prevNeedsRefresh = card.needsRefresh;
    final prevMarkedUsedAt = card.markedUsedAt;

    await widget.controller.markCardUsedAtCheckout(
      card.id!,
      estimatedRemainingGrosze: estimatedRemaining,
    );
    if (!mounted) return;
    _advanceAfterMark(
      card: card,
      stepIndex: stepIndex,
      plannedStep: plannedStep,
    );

    final message = estimatedRemaining != null
        ? 'Szacowane saldo: ~${AppFormatters.grosze(estimatedRemaining)} (do odświeżenia).'
        : 'Oznaczono do odświeżenia salda.';

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'Cofnij',
            onPressed: () {
              widget.controller.restoreCardCheckoutState(
                cardId: card.id!,
                previousBalanceGrosze: prevBalance,
                previousBalanceIsEstimated: prevEstimated,
                previousNeedsRefresh: prevNeedsRefresh,
                previousMarkedUsedAt: prevMarkedUsedAt,
              );
              if (mounted) {
                setState(() => _markedStepIndices.remove(stepIndex));
              }
            },
          ),
        ),
      );
  }

  Future<({int? estimatedRemainingGrosze})?> _showManualSpendEstimateSheet(
    GiftCard card,
  ) {
    final currentBal = card.balanceGrosze ?? 0;
    return showModalBottomSheet<({int? estimatedRemainingGrosze})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ManualSpendEstimateSheet(
        card: card,
        currentBalanceGrosze: currentBal,
      ),
    );
  }

  Future<void> _copyText(String text, String label) async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Skopiowano $label'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _openBarcodeFullscreen(GiftCard card) {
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
                      Text(
                        '${card.displayType} • ${card.formattedBalance}',
                        style: const TextStyle(
                          color: Colors.black87,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const Spacer(),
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
                      'Brak aktywnych kart i bonów',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Dodaj kartę lub bon, albo odbierz kody w zakładce „Kody”.',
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
        final activeStep = (widget.plannedSteps != null &&
                safeIndex < widget.plannedSteps!.length)
            ? widget.plannedSteps![safeIndex]
            : null;
        final isMarked = activeStep != null
            ? _markedStepIndices.contains(safeIndex)
            : (activeCard.isVoucher
                ? activeCard.isDepleted
                : activeCard.needsRefresh);
        final color = ZabkaCardProfiles.colorFor(
          activeCard.profileId,
          activeCard.productScope,
          isVoucher: activeCard.isVoucher,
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
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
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
                if (deck.length > 1)
                  _CheckoutStepStrip(
                    deckLength: deck.length,
                    currentIndex: safeIndex,
                    plannedSteps: widget.plannedSteps,
                    markedIndices: _markedStepIndices,
                    cards: deck,
                    onJumpTo: (idx) {
                      HapticFeedback.selectionClick();
                      _pageController.animateToPage(
                        idx,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                      );
                    },
                  ),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: deck.length,
                    onPageChanged: _handlePageChanged,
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
                        onCopyNumber: () => _copyText(
                          card.cardNumber,
                          card.isVoucher ? 'kod bonu' : 'numer karty',
                        ),
                        onCopyPin: () => _copyText(
                          card.isVoucher ? card.cardNumber : card.pin,
                          card.isVoucher ? 'kod bonu' : 'PIN',
                        ),
                        onZoomBarcode: () => _openBarcodeFullscreen(card),
                      );
                    },
                  ),
                ),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Padding(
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
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
                                              curve: Curves.easeOut,
                                            )
                                        : null,
                                    icon: const Icon(Icons.chevron_left),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    child: Text(
                                      'Karta ${safeIndex + 1} z ${deck.length}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    onPressed: safeIndex < deck.length - 1
                                        ? () => _pageController.nextPage(
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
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
                                    side:
                                        const BorderSide(color: Colors.white38),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                  ),
                                  onPressed: () {
                                    if (activeCard.isVoucher) {
                                      if (activeCard.promoCatalog != null) {
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                ProductCatalogScreen(
                                              initialCatalog:
                                                  activeCard.promoCatalog,
                                            ),
                                          ),
                                        );
                                      } else {
                                        launchUrl(
                                          Uri.parse(
                                            PromoProductCatalog
                                                .zabkaVouchersTermsUrl,
                                          ),
                                          mode: LaunchMode.externalApplication,
                                        );
                                      }
                                      return;
                                    }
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
                                  icon: Icon(
                                    activeCard.isVoucher
                                        ? (activeCard.promoCatalog != null
                                            ? Icons.shopping_bag_outlined
                                            : Icons.gavel_outlined)
                                        : Icons.refresh,
                                  ),
                                  label: Text(
                                    activeCard.isVoucher
                                        ? (activeCard.promoCatalog != null
                                            ? 'Produkty'
                                            : 'Regulamin')
                                        : 'Saldo',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 2,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: isMarked
                                        ? Colors.amber.shade700
                                        : const Color(0xFF00A859),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                  ),
                                  onPressed: () => _markUsedAndAdvance(
                                    activeCard,
                                    safeIndex,
                                    deck.length,
                                    activeStep,
                                  ),
                                  icon: Icon(
                                    isMarked
                                        ? Icons.check_circle
                                        : Icons.point_of_sale,
                                  ),
                                  label: Text(
                                    activeCard.isVoucher
                                        ? (isMarked
                                            ? 'Bon zużyty (0,00 zł)'
                                            : 'Oznacz bon jako zużyty')
                                        : (isMarked
                                            ? 'Użyta (do odświeżenia)'
                                            : (activeStep != null
                                                ? 'Użyto (→ ${AppFormatters.grosze(activeStep.remainingAfterGrosze)})'
                                                : 'Użyto przy kasie')),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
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

class _CheckoutStepStrip extends StatefulWidget {
  const _CheckoutStepStrip({
    required this.deckLength,
    required this.currentIndex,
    required this.plannedSteps,
    required this.markedIndices,
    required this.cards,
    required this.onJumpTo,
  });

  final int deckLength;
  final int currentIndex;
  final List<CardSpendStep>? plannedSteps;
  final Set<int> markedIndices;
  final List<GiftCard> cards;
  final ValueChanged<int> onJumpTo;

  @override
  State<_CheckoutStepStrip> createState() => _CheckoutStepStripState();
}

class _CheckoutStepStripState extends State<_CheckoutStepStrip> {
  final ScrollController _scrollCtrl = ScrollController();
  List<GlobalKey> _itemKeys = [];

  @override
  void initState() {
    super.initState();
    _syncKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollActiveIntoView(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant _CheckoutStepStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deckLength != widget.deckLength) {
      _syncKeys();
    }
    if (oldWidget.currentIndex != widget.currentIndex ||
        oldWidget.deckLength != widget.deckLength) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollActiveIntoView(animate: true);
      });
    }
  }

  void _syncKeys() {
    _itemKeys = List<GlobalKey>.generate(
      widget.deckLength,
      (_) => GlobalKey(),
    );
  }

  void _scrollActiveIntoView({required bool animate}) {
    if (!mounted) return;
    final idx = widget.currentIndex;
    if (idx < 0 || idx >= _itemKeys.length) return;
    final ctx = _itemKeys[idx].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: animate ? const Duration(milliseconds: 220) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plannedSteps = widget.plannedSteps;
    final isMultiTx = plannedSteps != null &&
        plannedSteps.any((s) => (s.totalTransactions ?? 1) > 1);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        controller: _scrollCtrl,
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.deckLength; i++) ...[
              if (isMultiTx &&
                  i > 0 &&
                  i < plannedSteps.length &&
                  plannedSteps[i].transactionIndex !=
                      plannedSteps[i - 1].transactionIndex)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'ZAKUP ${plannedSteps[i].transactionIndex}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              Builder(
                key: _itemKeys[i],
                builder: (_) {
                  final active = i == widget.currentIndex;
                  final step =
                      (plannedSteps != null && i < plannedSteps.length)
                          ? plannedSteps[i]
                          : null;
                  final done = step != null
                      ? widget.markedIndices.contains(i)
                      : (widget.cards[i].isVoucher
                          ? widget.cards[i].isDepleted
                          : widget.cards[i].needsRefresh);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => widget.onJumpTo(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: EdgeInsets.symmetric(
                          horizontal: active ? 10 : 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: done
                              ? const Color(0xFF00A859)
                              : (active
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.14)),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (done)
                              const Icon(
                                Icons.check,
                                size: 12,
                                color: Colors.white,
                              )
                            else
                              Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: active
                                      ? const Color(0xFF101814)
                                      : Colors.white70,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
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
    required this.onZoomBarcode,
  });

  final GiftCard card;
  final CardSpendStep? plannedStep;
  final int? stepIndex;
  final int? totalSteps;
  final VoidCallback onCopyNumber;
  final VoidCallback onCopyPin;
  final VoidCallback onZoomBarcode;

  static Color _bannerColorForStep(CardSpendStep step) {
    final tx = step.transactionIndex ?? 1;
    if ((step.totalTransactions ?? 1) > 1) {
      return switch (tx) {
        1 => step.willZeroOut
            ? const Color(0xFF008F4C)
            : const Color(0xFF1B4332),
        2 => step.willZeroOut
            ? const Color(0xFF007791)
            : const Color(0xFF164A5B),
        3 => step.willZeroOut
            ? const Color(0xFF6A1B9A)
            : const Color(0xFF4A1B6D),
        _ => const Color(0xFF283593),
      };
    }
    return step.willZeroOut
        ? const Color(0xFF00A859)
        : const Color(0xFF1E3A2F);
  }

  @override
  Widget build(BuildContext context) {
    final accent = ZabkaCardProfiles.colorFor(
      card.profileId,
      card.productScope,
      isVoucher: card.isVoucher,
    );
    final icon = ZabkaCardProfiles.iconFor(
      card.profileId,
      card.productScope,
      isVoucher: card.isVoucher,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plannedStep != null) ...[
                Builder(
                  builder: (_) {
                    final step = plannedStep!;
                    final isMultiTx = (step.totalTransactions ?? 1) > 1 &&
                        step.transactionIndex != null;
                    final isFirstOfLaterTx = isMultiTx &&
                        (step.transactionIndex ?? 1) > 1 &&
                        (step.stepInTransaction ?? 1) == 1;
                    final cardPos = step.stepInTransaction ?? stepIndex ?? 1;
                    final cardTotal = step.stepsInTransaction ?? totalSteps ?? 1;
                    final stepIcon = switch (cardPos) {
                      1 => Icons.looks_one,
                      2 => Icons.looks_two,
                      _ => Icons.credit_card,
                    };

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _bannerColorForStep(step),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(
                              stepIcon,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (isFirstOfLaterTx)
                                  Container(
                                    margin: const EdgeInsets.only(bottom: 4),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white24,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'NOWY PARAGON • ZAKUP ${step.transactionIndex}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                if (isMultiTx)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Text(
                                      'ZAKUP ${step.transactionIndex}/${step.totalTransactions}'
                                      '${step.transactionTargetGrosze != null ? ' (${AppFormatters.grosze(step.transactionTargetGrosze!)})' : ''}'
                                      ' • Karta $cardPos/$cardTotal',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 11,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ),
                                Text(
                                  step.card.isVoucher
                                      ? (step.forfeitedGrosze > 0
                                          ? 'Bon: pokryje ${AppFormatters.grosze(step.amountUsedGrosze)} (przepada ${AppFormatters.grosze(step.forfeitedGrosze)})'
                                          : 'Bon jednorazowy: pokryje ${AppFormatters.grosze(step.amountUsedGrosze)}')
                                      : (isMultiTx
                                          ? 'Pobierze ${AppFormatters.grosze(step.amountUsedGrosze)} '
                                              '${step.willZeroOut ? '→ zejdzie do 0,00 zł' : '→ zostanie ${AppFormatters.grosze(step.remainingAfterGrosze)}'}'
                                          : 'Karta $cardPos/$cardTotal: pobierze ${AppFormatters.grosze(step.amountUsedGrosze)} '
                                              '${step.willZeroOut ? '→ zejdzie do 0,00 zł' : '→ zostanie ${AppFormatters.grosze(step.remainingAfterGrosze)}'}'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                                if (step.isReusedFromPreviousTx)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      '↻ Ta sama karta co w poprzednim zakupie (szac. saldo: ${AppFormatters.grosze(step.startingBalanceGrosze)})',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Container(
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
                                Flexible(
                                  child: Text(
                                    card.displayType,
                                    style: TextStyle(
                                      color: accent,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              card.formattedBalance,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: card.isDepleted
                                    ? Colors.red.shade700
                                    : const Color(0xFF006837),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (card.balanceIsEstimated)
                              Text(
                                'szacowane',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.orange.shade800,
                                ),
                              ),
                          ],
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
                    const SizedBox(height: 16),
                    // Pure white quiet zone around CODE128 barcode — tap to zoom fullscreen!
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: onZoomBarcode,
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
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
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: onCopyNumber,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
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
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.copy,
                                size: 16,
                                color: Colors.black45,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 24),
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
                          color: card.isVoucher
                              ? accent.withValues(alpha: 0.08)
                              : const Color(0xFFF0F6F2),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (card.isVoucher
                                    ? accent
                                    : const Color(0xFF006837))
                                .withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              card.isVoucher
                                  ? 'KOD BONU RABATOWEGO'
                                  : 'PIN DO KASY',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.4,
                                color: Colors.black54,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    card.isVoucher
                                        ? card.formattedCardNumber
                                        : card.pin.split('').join(' '),
                                    style: TextStyle(
                                      fontSize: card.isVoucher ? 34 : 38,
                                      fontWeight: FontWeight.w900,
                                      fontFamily:
                                          card.isVoucher ? 'monospace' : null,
                                      letterSpacing: card.isVoucher ? 3.5 : 4,
                                      color: card.isVoucher
                                          ? accent
                                          : const Color(0xFF004D28),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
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
                            ),
                            if (card.isVoucher) ...[
                              const SizedBox(height: 6),
                              const Text(
                                'Bon jednorazowy • bez reszty',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            card.expiresAt != null
                                ? '${card.isVoucher ? 'Ważny do' : 'Ważna do'}: ${AppFormatters.date(card.expiresAt)}'
                                : (card.expiresAtRaw != null
                                    ? '${card.isVoucher ? 'Ważny do' : 'Ważna do'}: ${card.expiresAtRaw}'
                                    : 'Ważność: nieznana'),
                            overflow: TextOverflow.ellipsis,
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
                        ),
                        if (!card.isVoucher) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Sprawdzono: ${AppFormatters.date(card.lastCheckedAt, fallback: 'brak')}',
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.black45,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (card.notes != null && card.notes!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          card.notes!,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManualSpendEstimateSheet extends StatefulWidget {
  const _ManualSpendEstimateSheet({
    required this.card,
    required this.currentBalanceGrosze,
  });

  final GiftCard card;
  final int currentBalanceGrosze;

  @override
  State<_ManualSpendEstimateSheet> createState() =>
      _ManualSpendEstimateSheetState();
}

class _ManualSpendEstimateSheetState extends State<_ManualSpendEstimateSheet> {
  final _spentCtrl = TextEditingController();

  @override
  void dispose() {
    _spentCtrl.dispose();
    super.dispose();
  }

  int? get _parsedSpentGrosze =>
      ZabkaHtmlParser.parseAmountToGrosze(_spentCtrl.text);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final spent = _parsedSpentGrosze;
    final computedRemaining = spent != null && spent > 0
        ? (widget.currentBalanceGrosze - spent)
            .clamp(0, widget.currentBalanceGrosze)
        : null;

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
              'Użyto karty przy kasie',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Obecne saldo: ${widget.card.formattedBalance}. Ile zostało po zakupie?',
              style: TextStyle(fontSize: 13, color: colors.mutedText),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(
                (estimatedRemainingGrosze: 0),
              ),
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Wydano całość (0,00 zł)'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop(
                (estimatedRemainingGrosze: null),
              ),
              icon: const Icon(Icons.schedule),
              label: const Text('Zostaw bez zmian (odświeżę później)'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _spentCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Albo wpisz wydaną kwotę',
                      hintText: 'np. 12,50',
                      suffixText: 'zł',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.tonal(
                  onPressed: computedRemaining == null
                      ? null
                      : () => Navigator.of(context).pop(
                            (estimatedRemainingGrosze: computedRemaining),
                          ),
                  child: Text(
                    computedRemaining != null
                        ? '→ ~${AppFormatters.grosze(computedRemaining)}'
                        : 'Odejmij',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
