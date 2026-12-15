import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/promo_product_catalog.dart';
import '../../models/gift_card.dart';
import '../../services/card_optimizer.dart';
import '../../services/zabka_html_parser.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';
import 'checkout_screen.dart';
import 'product_catalog_screen.dart';

enum _CategoryScopeKind { all, promoCatalog, displayType, customGroup, product }

class PaymentPlannerScreen extends StatefulWidget {
  const PaymentPlannerScreen({super.key, required this.controller});

  final WalletController controller;

  @override
  State<PaymentPlannerScreen> createState() => _PaymentPlannerScreenState();
}

class _PaymentPlannerScreenState extends State<PaymentPlannerScreen> {
  static const int _maxTransactions = 4;

  final List<TextEditingController> _amountCtrls = [];
  final List<FocusNode> _focusNodes = [];
  int _activeTxIndex = 0;

  _CategoryScopeKind _scopeKind = _CategoryScopeKind.all;
  PromoCatalogId? _selectedCatalog;
  String? _selectedDisplayType;
  String? _selectedCustomGroup;
  PromoProductItem? _selectedProduct;
  Set<PromoCatalogId>? _selectedProductCatalogs;
  bool _includeUniversal = true;

  @override
  void initState() {
    super.initState();
    final initialCount =
        widget.controller.plannerTransactionCount.clamp(1, _maxTransactions);
    for (var i = 0; i < initialCount; i++) {
      _amountCtrls.add(TextEditingController());
      _focusNodes.add(FocusNode());
      _attachFocusListener(i);
    }
  }

  @override
  void dispose() {
    for (final c in _amountCtrls) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _attachFocusListener(int index) {
    final node = _focusNodes[index];
    node.addListener(() {
      if (node.hasFocus && mounted) {
        final currentIdx = _focusNodes.indexOf(node);
        if (currentIdx >= 0 && currentIdx != _activeTxIndex) {
          setState(() => _activeTxIndex = currentIdx);
        }
      }
    });
  }

  void _setTransactionCount(int count) {
    final clamped = count.clamp(1, _maxTransactions);
    if (clamped == _amountCtrls.length) return;
    HapticFeedback.selectionClick();
    widget.controller.setPlannerTransactionCount(clamped);
    setState(() {
      while (_amountCtrls.length < clamped) {
        _amountCtrls.add(TextEditingController());
        _focusNodes.add(FocusNode());
        _attachFocusListener(_focusNodes.length - 1);
      }
      while (_amountCtrls.length > clamped) {
        _amountCtrls.removeLast().dispose();
        _focusNodes.removeLast().dispose();
      }
      if (_activeTxIndex >= _amountCtrls.length) {
        _activeTxIndex = _amountCtrls.length - 1;
      }
    });
  }

  List<int> get _parsedAmountsGrosze => _amountCtrls
      .map((c) => ZabkaHtmlParser.parseAmountToGrosze(c.text) ?? 0)
      .toList();

  List<int> get _validTargetAmountsGrosze =>
      _parsedAmountsGrosze.where((v) => v > 0).toList();

  void _applyAmountToActive(String text) {
    HapticFeedback.selectionClick();
    final idx = _activeTxIndex.clamp(0, _amountCtrls.length - 1);
    setState(() {
      _amountCtrls[idx].text = text;
      _amountCtrls[idx].selection = TextSelection.collapsed(
        offset: text.length,
      );
      if (idx + 1 < _amountCtrls.length &&
          _amountCtrls[idx + 1].text.trim().isEmpty) {
        _activeTxIndex = idx + 1;
      }
    });
  }

  void _copyFirstToAll() {
    final firstText = _amountCtrls.first.text.trim();
    if (firstText.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      for (var i = 1; i < _amountCtrls.length; i++) {
        _amountCtrls[i].text = firstText;
      }
    });
  }

  void _clearAllAmounts() {
    HapticFeedback.selectionClick();
    setState(() {
      for (final c in _amountCtrls) {
        c.clear();
      }
      _activeTxIndex = 0;
    });
  }

  Future<void> _pickProductFromCatalog() async {
    final picked = await Navigator.of(context)
        .push<({PromoProductItem item, Set<PromoCatalogId> catalogs})>(
      MaterialPageRoute(
        builder: (_) => const ProductCatalogScreen(selectionMode: true),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _scopeKind = _CategoryScopeKind.product;
      _selectedProduct = picked.item;
      _selectedProductCatalogs = picked.catalogs;
      if (picked.item.nominalGrosze != null) {
        final zl = picked.item.nominalGrosze! ~/ 100;
        final gr = picked.item.nominalGrosze! % 100;
        final formatted =
            gr == 0 ? '$zl' : '$zl,${gr.toString().padLeft(2, '0')}';
        final idx = _activeTxIndex.clamp(0, _amountCtrls.length - 1);
        _amountCtrls[idx].text = formatted;
      }
    });
  }

  void _openPlanInCheckout(MultiTransactionPlan plan) {
    final steps = plan.flattenedSteps;
    if (steps.isEmpty) return;
    HapticFeedback.lightImpact();
    final txCount = plan.transactions.length;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CheckoutScreen(
          controller: widget.controller,
          initialCards: steps.map((s) => s.card).toList(),
          title: txCount > 1
              ? 'Plan: $txCount zakupy (${AppFormatters.grosze(plan.totalTargetGrosze)})'
              : 'Plan płatności (${AppFormatters.grosze(plan.totalTargetGrosze)})',
          plannedSteps: steps,
        ),
      ),
    );
  }

  void _openSingleTxInCheckout(MultiTransactionPlan plan, int txIndex) {
    final steps = plan.stepsForTransaction(txIndex);
    if (steps.isEmpty) return;
    HapticFeedback.lightImpact();
    final tx = plan.transactions[txIndex];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CheckoutScreen(
          controller: widget.controller,
          initialCards: steps.map((s) => s.card).toList(),
          title:
              'Zakup ${txIndex + 1}/${plan.transactions.length} (${AppFormatters.grosze(tx.targetGrosze)})',
          plannedSteps: steps,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final allCards = widget.controller.cards;
        final activeEligibleAll = CardPaymentOptimizer.filterEligibleCards(
          allCards: allCards,
        );

        final activeTypes = widget.controller.activeCards
            .map((c) => c.displayType)
            .toSet()
            .toList()
          ..sort();
        final customGroups = widget.controller.groups.map((g) => g.name).toList();

        final eligible = switch (_scopeKind) {
          _CategoryScopeKind.all => activeEligibleAll,
          _CategoryScopeKind.promoCatalog =>
            CardPaymentOptimizer.filterEligibleCards(
              allCards: allCards,
              allowedCatalogs:
                  _selectedCatalog != null ? {_selectedCatalog!} : null,
              includeUniversal: _includeUniversal,
            ),
          _CategoryScopeKind.product => CardPaymentOptimizer.filterEligibleCards(
              allCards: allCards,
              allowedCatalogs: _selectedProductCatalogs,
              includeUniversal: _includeUniversal,
            ),
          _CategoryScopeKind.displayType =>
            CardPaymentOptimizer.filterEligibleCards(
              allCards: allCards,
              displayTypeFilter: _selectedDisplayType,
              includeUniversal: _includeUniversal,
            ),
          _CategoryScopeKind.customGroup =>
            CardPaymentOptimizer.filterEligibleCards(
              allCards: allCards,
              customGroupFilter: _selectedCustomGroup,
              includeUniversal: _includeUniversal,
            ),
        };

        final parsedAmounts = _parsedAmountsGrosze;
        final validTargets = _validTargetAmountsGrosze;
        final totalTargetGrosze =
            validTargets.fold<int>(0, (acc, v) => acc + v);
        final txSlots = _amountCtrls.length;
        final emptySlotNumbers = [
          for (var i = 0; i < parsedAmounts.length; i++)
            if (parsedAmounts[i] <= 0) i + 1,
        ];

        final result = CardPaymentOptimizer.optimizeMultipleTransactions(
          eligibleCards: eligible,
          targetAmountsGrosze: validTargets,
        );
        final colors = AppColors.of(context);
        final isWide = MediaQuery.sizeOf(context).width >= 720;

        final controlsSection = _buildControlsColumn(
          context: context,
          colors: colors,
          allCards: allCards,
          activeEligibleAll: activeEligibleAll,
          activeTypes: activeTypes,
          customGroups: customGroups,
          parsedAmounts: parsedAmounts,
          validTargets: validTargets,
          totalTargetGrosze: totalTargetGrosze,
          txSlots: txSlots,
          emptySlotNumbers: emptySlotNumbers,
          result: result,
        );

        final resultsSection = _buildResultsWidgets(
          context: context,
          colors: colors,
          txSlots: txSlots,
          validTargets: validTargets,
          totalTargetGrosze: totalTargetGrosze,
          result: result,
        );

        return Scaffold(
          appBar: AppBar(
            title: const Text('Dobierz karty do zakupu'),
            actions: [
              if (validTargets.isNotEmpty)
                IconButton(
                  tooltip: 'Wyczyść wszystkie kwoty',
                  icon: const Icon(Icons.backspace_outlined),
                  onPressed: _clearAllAmounts,
                ),
            ],
          ),
          body: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 400,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [controlsSection],
                      ),
                    ),
                    VerticalDivider(width: 1, color: colors.border),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: resultsSection,
                      ),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    controlsSection,
                    const SizedBox(height: 14),
                    ...resultsSection,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildControlsColumn({
    required BuildContext context,
    required AppColors colors,
    required List<GiftCard> allCards,
    required List<GiftCard> activeEligibleAll,
    required List<String> activeTypes,
    required List<String> customGroups,
    required List<int> parsedAmounts,
    required List<int> validTargets,
    required int totalTargetGrosze,
    required int txSlots,
    required List<int> emptySlotNumbers,
    required MultiTransactionOptimizationResult result,
  }) {
    final firstAmountGrosze =
        parsedAmounts.isNotEmpty ? parsedAmounts.first : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Transaction count + amount inputs + product picker card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Liczba zakupów (maks. 2 karty na paragon)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 9),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 1, label: Text('1')),
                    ButtonSegment(value: 2, label: Text('2')),
                    ButtonSegment(value: 3, label: Text('3')),
                    ButtonSegment(value: 4, label: Text('4')),
                  ],
                  selected: {txSlots},
                  onSelectionChanged: (set) => _setTransactionCount(set.first),
                ),
                const SizedBox(height: 11),
                for (var i = 0; i < txSlots; i++) ...[
                  TextField(
                    controller: _amountCtrls[i],
                    focusNode: _focusNodes[i],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onTap: () {
                      if (_activeTxIndex != i) {
                        setState(() => _activeTxIndex = i);
                      }
                    },
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: txSlots == 1
                          ? 'Kwota do zapłaty'
                          : 'Zakup ${i + 1}${_activeTxIndex == i ? ' (aktywne)' : ''}',
                      hintText: 'np. 50 lub 24,99',
                      suffixText: 'zł',
                      prefixIcon: Icon(
                        txSlots == 1
                            ? Icons.calculate_outlined
                            : switch (i) {
                                0 => Icons.looks_one_outlined,
                                1 => Icons.looks_two_outlined,
                                2 => Icons.looks_3_outlined,
                                _ => Icons.looks_4_outlined,
                              },
                      ),
                      suffixIcon: _amountCtrls[i].text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _amountCtrls[i].clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                  ),
                  if (i < txSlots - 1) const SizedBox(height: 9),
                ],
                if (txSlots > 1 && validTargets.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Łącznie (${validTargets.length} ${_txNoun(validTargets.length)}): '
                          '${AppFormatters.grosze(totalTargetGrosze)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.accentText,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (firstAmountGrosze > 0)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: _copyFirstToAll,
                          icon: const Icon(Icons.copy_all, size: 16),
                          label: Text(
                            'Wszystkie po ${_amountCtrls.first.text.trim()} zł',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ],
                if (txSlots > 1 &&
                    validTargets.isNotEmpty &&
                    emptySlotNumbers.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Uzupełnij też: ${emptySlotNumbers.map((n) => 'Zakup $n').join(', ')}, aby policzyć pełny plan dla wszystkich $txSlots zakupów.',
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.warningText,
                    ),
                  ),
                ],
                const SizedBox(height: 9),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [20, 25, 30, 40, 50, 70, 100].map((zl) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('$zl zł'),
                          onPressed: () => _applyAmountToActive('$zl'),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _pickProductFromCatalog,
                  icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                  label: Text(
                    _selectedProduct != null
                        ? 'Produkt: ${_selectedProduct!.name}'
                        : 'Wybierz produkt (Steam, Pizza...)',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Compact single-line category selector card with live counts
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Kategoria kart',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${result.eligibleCount} ${_cardsNoun(result.eligibleCount)} • ${AppFormatters.grosze(result.totalAvailableGrosze)}',
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.mutedText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('Wszystkie (${activeEligibleAll.length})'),
                          selected: _scopeKind == _CategoryScopeKind.all,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _scopeKind = _CategoryScopeKind.all;
                              _selectedProduct = null;
                            });
                          },
                        ),
                      ),
                      for (final cat in PromoCatalogId.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${_shortLabel(cat.shortLabel)} (${activeEligibleAll.where((c) => c.promoCatalog == cat).length})',
                            ),
                            selected:
                                _scopeKind == _CategoryScopeKind.promoCatalog &&
                                    _selectedCatalog == cat,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _scopeKind = _CategoryScopeKind.promoCatalog;
                                _selectedCatalog = cat;
                                _selectedProduct = null;
                              });
                            },
                          ),
                        ),
                      for (final type in activeTypes)
                        if (!PromoCatalogId.values
                            .any((cat) => cat.shortLabel == type))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                '$type (${activeEligibleAll.where((c) => c.displayType == type).length})',
                              ),
                              selected: _scopeKind ==
                                      _CategoryScopeKind.displayType &&
                                  _selectedDisplayType == type,
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _scopeKind = _CategoryScopeKind.displayType;
                                  _selectedDisplayType = type;
                                  _selectedProduct = null;
                                });
                              },
                            ),
                          ),
                      for (final grp in customGroups)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.folder, size: 15),
                            label: Text(
                              '$grp (${activeEligibleAll.where((c) => c.customGroup == grp).length})',
                            ),
                            selected:
                                _scopeKind == _CategoryScopeKind.customGroup &&
                                    _selectedCustomGroup == grp,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _scopeKind = _CategoryScopeKind.customGroup;
                                _selectedCustomGroup = grp;
                                _selectedProduct = null;
                              });
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                if (_scopeKind != _CategoryScopeKind.all) ...[
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Uwzględnij karty uniwersalne',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    value: _includeUniversal,
                    onChanged: (v) => setState(() => _includeUniversal = v),
                  ),
                ],
                if (result.unknownBalanceCount > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Pominięto ${result.unknownBalanceCount} ${_cardsNoun(result.unknownBalanceCount)} bez sprawdzonego salda.',
                    style: TextStyle(fontSize: 11, color: colors.warningText),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildResultsWidgets({
    required BuildContext context,
    required AppColors colors,
    required int txSlots,
    required List<int> validTargets,
    required int totalTargetGrosze,
    required MultiTransactionOptimizationResult result,
  }) {
    if (validTargets.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calculate_outlined,
                  size: 44,
                  color: colors.mutedText.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 10),
                Text(
                  txSlots == 1
                      ? 'Wpisz kwotę zakupu, aby dobrać najlepsze karty.'
                      : 'Wpisz kwoty kolejnych zakupów, aby rozłożyć karty między paragony.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.mutedText),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    if (result.plans.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Text(
              'Brak kart ze znanym saldem w tej kategorii. Odśwież salda lub zmień filtr.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ];
    }

    return [
      Text(
        validTargets.length == 1
            ? 'Proponowane układy'
            : 'Plany na ${validTargets.length} ${_txNoun(validTargets.length)} '
                '(${AppFormatters.grosze(totalTargetGrosze)})',
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      for (var i = 0; i < result.plans.length; i++) ...[
        _MultiPlanCard(
          rank: i + 1,
          plan: result.plans[i],
          onOpenAllInCheckout: () => _openPlanInCheckout(result.plans[i]),
          onOpenSingleTxInCheckout: (txIdx) =>
              _openSingleTxInCheckout(result.plans[i], txIdx),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  static String _shortLabel(String label) {
    final idx = label.indexOf(' (');
    return idx > 0 ? label.substring(0, idx) : label;
  }

  static String _txNoun(int count) {
    if (count == 1) return 'zakup';
    if (count >= 2 && count <= 4) return 'zakupy';
    return 'zakupów';
  }

  static String _cardsNoun(int count) {
    if (count == 1) return 'karta';
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)) {
      return 'karty';
    }
    return 'kart';
  }
}

class _MultiPlanCard extends StatelessWidget {
  const _MultiPlanCard({
    required this.rank,
    required this.plan,
    required this.onOpenAllInCheckout,
    required this.onOpenSingleTxInCheckout,
  });

  final int rank;
  final MultiTransactionPlan plan;
  final VoidCallback onOpenAllInCheckout;
  final ValueChanged<int> onOpenSingleTxInCheckout;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isBest = rank == 1;
    final isMulti = plan.transactions.length > 1;
    final badgeColor = plan.isExactMatch
        ? colors.accentText
        : (plan.coversFully ? colors.accentText : colors.warningText);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isBest ? badgeColor : colors.border,
          width: isBest ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isBest ? 'NAJLEPSZY WYBÓR' : 'OPCJA #$rank',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: badgeColor,
                    ),
                  ),
                ),
                if (plan.zeroedCardsCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.successSurface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _zeroedBadgeText(plan.zeroedCardsCount),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.successText,
                      ),
                    ),
                  ),
                if (isMulti && plan.reusedCardsCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.subtleSurface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '↻ Ponowne użycie karty',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.accentText,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              plan.summaryReason,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 10),
            for (var txIdx = 0; txIdx < plan.transactions.length; txIdx++) ...[
              _TransactionBlock(
                txIndex: txIdx,
                showHeader: isMulti,
                txPlan: plan.transactions[txIdx],
                onOpenTxInCheckout: plan.transactions[txIdx].steps.isNotEmpty
                    ? () => onOpenSingleTxInCheckout(txIdx)
                    : null,
              ),
              if (txIdx < plan.transactions.length - 1)
                const SizedBox(height: 10),
            ],
            if (plan.totalForfeitedGrosze > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: colors.warningSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: colors.warningText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Z bonu przepadnie ${AppFormatters.grosze(plan.totalForfeitedGrosze)} (bon jednorazowy, bez reszty).',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: colors.warningText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (plan.totalCashToPayGrosze > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: colors.warningSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.payments_outlined,
                      size: 18,
                      color: colors.warningText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isMulti
                            ? 'Łączna dopłata gotówką / kartą: ${AppFormatters.grosze(plan.totalCashToPayGrosze)}'
                            : 'Dopłata gotówką / kartą: ${AppFormatters.grosze(plan.totalCashToPayGrosze)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: colors.warningText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (plan.orderedCards.isNotEmpty) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onOpenAllInCheckout,
                icon: const Icon(Icons.qr_code_2),
                label: Text(_checkoutButtonLabel(plan)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _zeroedBadgeText(int count) {
    if (count == 1) return 'Zeruje 1 kartę';
    if (count >= 2 && count <= 4) return 'Zeruje $count karty!';
    return 'Zeruje $count kart!';
  }

  static String _checkoutButtonLabel(MultiTransactionPlan plan) {
    if (plan.transactions.length > 1) {
      final n = plan.transactions.length;
      final txLabel = n >= 2 && n <= 4 ? '$n zakupy' : '$n zakupów';
      return 'Otwórz plan w Kasie ($txLabel)';
    }
    return plan.totalStepsCount == 2
        ? 'Otwórz obie karty w Kasie'
        : 'Otwórz w Kasie';
  }
}

class _TransactionBlock extends StatelessWidget {
  const _TransactionBlock({
    required this.txIndex,
    required this.showHeader,
    required this.txPlan,
    this.onOpenTxInCheckout,
  });

  final int txIndex;
  final bool showHeader;
  final CardPaymentPlan txPlan;
  final VoidCallback? onOpenTxInCheckout;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Zakup ${txIndex + 1} • ${AppFormatters.grosze(txPlan.targetGrosze)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: colors.mutedText,
                    letterSpacing: 0.2,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (txPlan.cashToPayGrosze > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    'dopłata ${AppFormatters.grosze(txPlan.cashToPayGrosze)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: colors.warningText,
                    ),
                  ),
                ),
              if (onOpenTxInCheckout != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: onOpenTxInCheckout,
                  icon: const Icon(Icons.qr_code_2, size: 15),
                  label: const Text('Kasa', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (txPlan.steps.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colors.subtleSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Brak wolnych kart — zapłać gotówką / kartą (${AppFormatters.grosze(txPlan.cashToPayGrosze)})',
              style: TextStyle(fontSize: 12, color: colors.mutedText),
            ),
          )
        else
          for (var i = 0; i < txPlan.steps.length; i++) ...[
            _StepRow(index: i + 1, step: txPlan.steps[i]),
            if (i < txPlan.steps.length - 1) const SizedBox(height: 6),
          ],
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.index, required this.step});

  final int index;
  final CardSpendStep step;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final codeLabel = step.card.isVoucher
        ? 'Bon ${step.card.formattedCardNumber}'
        : '•••• ${step.card.cardNumber.length >= 4 ? step.card.cardNumber.substring(step.card.cardNumber.length - 4) : step.card.cardNumber}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.subtleSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: scheme.primary,
            child: Text(
              '$index',
              style: TextStyle(
                color: scheme.onPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${step.card.displayType} • $codeLabel',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    if (step.isReusedFromPreviousTx)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accentText.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'ta sama karta',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: colors.accentText,
                          ),
                        ),
                      ),
                  ],
                ),
                Text(
                  'Saldo: ${AppFormatters.grosze(step.startingBalanceGrosze)} → pobierze ${AppFormatters.grosze(step.amountUsedGrosze)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.mutedText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: step.forfeitedGrosze > 0
                  ? colors.warningSurface
                  : (step.willZeroOut
                      ? colors.successSurface
                      : colors.border.withValues(alpha: 0.5)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              step.forfeitedGrosze > 0
                  ? 'przepada ${AppFormatters.grosze(step.forfeitedGrosze)}'
                  : (step.willZeroOut
                      ? '→ 0,00 zł'
                      : 'zost. ${AppFormatters.grosze(step.remainingAfterGrosze)}'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: step.forfeitedGrosze > 0
                    ? colors.warningText
                    : (step.willZeroOut ? colors.successText : scheme.onSurface),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
