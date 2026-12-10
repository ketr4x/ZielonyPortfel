import 'package:flutter/material.dart';

import '../../data/promo_product_catalog.dart';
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
  final _amountCtrl = TextEditingController();
  _CategoryScopeKind _scopeKind = _CategoryScopeKind.all;
  PromoCatalogId? _selectedCatalog;
  String? _selectedDisplayType;
  String? _selectedCustomGroup;
  PromoProductItem? _selectedProduct;
  Set<PromoCatalogId>? _selectedProductCatalogs;
  bool _includeUniversal = true;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  int get _targetGrosze =>
      ZabkaHtmlParser.parseAmountToGrosze(_amountCtrl.text) ?? 0;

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
        _amountCtrl.text =
            gr == 0 ? '$zl' : '$zl,${gr.toString().padLeft(2, '0')}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final allCards = widget.controller.cards;

        // Collect distinct display types and custom groups present in active cards.
        final activeTypes = widget.controller.activeCards
            .map((c) => c.displayType)
            .toSet()
            .toList()
          ..sort();
        final customGroups = widget.controller.groups.map((g) => g.name).toList();

        final eligible = switch (_scopeKind) {
          _CategoryScopeKind.all => CardPaymentOptimizer.filterEligibleCards(
              allCards: allCards,
            ),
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

        final result = CardPaymentOptimizer.optimize(
          eligibleCards: eligible,
          targetGrosze: _targetGrosze,
        );
        final colors = AppColors.of(context);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Dobierz karty do zakupu'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Amount + product picker card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Wpisz kwotę zakupu (limit: max 2 karty / transakcja)',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Kwota do zapłaty',
                          hintText: 'np. 50 lub 24,99',
                          suffixText: 'zł',
                          prefixIcon: const Icon(Icons.calculate_outlined),
                          suffixIcon: _amountCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _amountCtrl.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [20, 25, 30, 40, 50, 70, 100].map((zl) {
                          return ActionChip(
                            label: Text('$zl zł'),
                            onPressed: () {
                              _amountCtrl.text = '$zl';
                              setState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _pickProductFromCatalog,
                        icon: const Icon(Icons.shopping_bag_outlined),
                        label: Text(
                          _selectedProduct != null
                              ? 'Produkt: ${_selectedProduct!.name}'
                              : 'Albo wybierz produkt z regulaminu (Steam, Allegro, Milka...)',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Category filter card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Kategoria kart',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('Wszystkie aktywne'),
                            selected: _scopeKind == _CategoryScopeKind.all,
                            onSelected: (_) => setState(() {
                              _scopeKind = _CategoryScopeKind.all;
                              _selectedProduct = null;
                            }),
                          ),
                          for (final cat in PromoCatalogId.values)
                            ChoiceChip(
                              label: Text(cat.shortLabel),
                              selected: _scopeKind ==
                                      _CategoryScopeKind.promoCatalog &&
                                  _selectedCatalog == cat,
                              onSelected: (_) => setState(() {
                                _scopeKind = _CategoryScopeKind.promoCatalog;
                                _selectedCatalog = cat;
                                _selectedProduct = null;
                              }),
                            ),
                          for (final type in activeTypes)
                            if (type !=
                                    PromoCatalogId
                                        .milkaNussbeisserGaming.shortLabel &&
                                type !=
                                    PromoCatalogId.sevenDaysGaming.shortLabel)
                              ChoiceChip(
                                label: Text(type),
                                selected: _scopeKind ==
                                        _CategoryScopeKind.displayType &&
                                    _selectedDisplayType == type,
                                onSelected: (_) => setState(() {
                                  _scopeKind = _CategoryScopeKind.displayType;
                                  _selectedDisplayType = type;
                                  _selectedProduct = null;
                                }),
                              ),
                          for (final grp in customGroups)
                            ChoiceChip(
                              avatar: const Icon(Icons.folder, size: 16),
                              label: Text(grp),
                              selected: _scopeKind ==
                                      _CategoryScopeKind.customGroup &&
                                  _selectedCustomGroup == grp,
                              onSelected: (_) => setState(() {
                                _scopeKind = _CategoryScopeKind.customGroup;
                                _selectedCustomGroup = grp;
                                _selectedProduct = null;
                              }),
                            ),
                        ],
                      ),
                      if (_scopeKind != _CategoryScopeKind.all) ...[
                        const SizedBox(height: 6),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text(
                            'Uwzględnij także zwykłe karty uniwersalne',
                            style: TextStyle(fontSize: 13),
                          ),
                          value: _includeUniversal,
                          onChanged: (v) =>
                              setState(() => _includeUniversal = v),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        'Pasujące karty w portfelu: ${result.eligibleCount} '
                        '(łączne znane saldo: ${AppFormatters.grosze(result.totalAvailableGrosze)})'
                        '${result.unknownBalanceCount > 0 ? ' • ${result.unknownBalanceCount} bez sprawdzonego salda' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Results section
              if (_targetGrosze <= 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'Wpisz kwotę powyżej, aby dobrać najlepsze 1–2 karty i dobić kupony do 0,00 zł.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.mutedText),
                    ),
                  ),
                )
              else if (result.plans.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(
                      'Brak pasujących kart ze znanym dodatnim saldem w tej kategorii. Odśwież salda swoich kart lub zmień kategorię.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else ...[
                Text(
                  'Najlepsze kombinacje (max 2 karty)',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < result.plans.length; i++) ...[
                  _PlanCard(
                    rank: i + 1,
                    plan: result.plans[i],
                    onOpenInCheckout: () {
                      final plan = result.plans[i];
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CheckoutScreen(
                            controller: widget.controller,
                            initialCards: plan.orderedCards,
                            title:
                                'Plan płatności (${AppFormatters.grosze(plan.targetGrosze)})',
                            plannedSteps: plan.steps,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.rank,
    required this.plan,
    required this.onOpenInCheckout,
  });

  final int rank;
  final CardPaymentPlan plan;
  final VoidCallback onOpenInCheckout;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isBest = rank == 1;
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
            Row(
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
                const SizedBox(width: 8),
                if (plan.zeroedCardsCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.successSurface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      plan.zeroedCardsCount == 2
                          ? 'Zeruje 2 karty!'
                          : 'Zeruje 1 kartę',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.successText,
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
            for (var i = 0; i < plan.steps.length; i++) ...[
              _StepRow(index: i + 1, step: plan.steps[i]),
              if (i < plan.steps.length - 1) const SizedBox(height: 6),
            ],
            if (plan.cashToPayGrosze > 0) ...[
              const SizedBox(height: 8),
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
                        'Dopłata gotówką / kartą: ${AppFormatters.grosze(plan.cashToPayGrosze)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: colors.warningText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onOpenInCheckout,
              icon: const Icon(Icons.qr_code_2),
              label: Text(
                plan.steps.length == 2
                    ? 'Otwórz obie karty w Trybie Kasy (w kolejności)'
                    : 'Otwórz tę kartę w Trybie Kasy',
              ),
            ),
          ],
        ),
      ),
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
                Text(
                  '${step.card.displayType} • •••• ${step.card.cardNumber.length >= 4 ? step.card.cardNumber.substring(step.card.cardNumber.length - 4) : step.card.cardNumber}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  'Saldo: ${step.card.formattedBalance} → pobierze ${AppFormatters.grosze(step.amountUsedGrosze)}',
                  style: TextStyle(fontSize: 12, color: colors.mutedText),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: step.willZeroOut
                  ? colors.successSurface
                  : colors.border.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              step.willZeroOut
                  ? '→ 0,00 zł'
                  : 'zost. ${AppFormatters.grosze(step.remainingAfterGrosze)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color:
                    step.willZeroOut ? colors.successText : scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
