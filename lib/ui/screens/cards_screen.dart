import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
import '../../models/promo_code.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/add_card_sheet.dart';
import '../widgets/formatters.dart';
import 'card_detail_screen.dart';
import 'checkout_screen.dart';
import 'payment_planner_screen.dart';
import 'product_catalog_screen.dart';
import 'webview_queue_screen.dart';

class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, required this.controller});

  final WalletController controller;

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  bool _selectionMode = false;
  final Set<int> _selectedIds = {};

  bool _searchExpanded = false;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  WalletController get controller => widget.controller;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _searchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    _searchCtrl.clear();
    controller.setSearchQuery('');
    setState(() => _searchExpanded = false);
  }

  void _enterSelectionWith(int cardId) {
    HapticFeedback.mediumImpact();
    setState(() {
      _selectionMode = true;
      _selectedIds.add(cardId);
    });
  }

  void _toggleSelectionMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedIds.clear();
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleCardSelected(int cardId) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedIds.remove(cardId)) {
        _selectedIds.add(cardId);
      }
      if (_selectedIds.isEmpty) {
        _selectionMode = false;
      }
    });
  }

  List<GiftCard> _resolveSelectedCards() {
    return controller.cards
        .where((c) => c.id != null && _selectedIds.contains(c.id))
        .toList();
  }

  Future<void> _archiveDepletedOneTap() async {
    final verified = controller.verifiedDepletedCards;
    final allDepleted = controller.unarchivedDepletedCards;
    if (allDepleted.isEmpty) return;

    if (verified.isNotEmpty) {
      HapticFeedback.mediumImpact();
      final archived =
          await controller.archiveAllDepletedCards(includeEstimated: false);
      if (!mounted) return;
      final remainingEstimated = allDepleted.length - verified.length;
      final note = remainingEstimated > 0
          ? ' ($remainingEstimated z szacowanym saldem zostawiono do odświeżenia).'
          : '.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Zarchiwizowano $archived ${_cardsWord(archived)} 0,00 zł$note',
          ),
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Zarchiwizować szacowane 0,00 zł?'),
        content: Text(
          'Te ${allDepleted.length} ${_cardsWord(allDepleted.length)} mają szacowane saldo 0,00 zł po kasie, ale nie zostały jeszcze potwierdzone na zabka.pl. Zarchiwizować mimo to?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Archiwizuj'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    HapticFeedback.mediumImpact();
    final archived =
        await controller.archiveAllDepletedCards(includeEstimated: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Zarchiwizowano $archived ${_cardsWord(archived)} 0,00 zł.',
        ),
      ),
    );
  }

  Future<void> _bulkAssignGroup(List<GiftCard> selected) async {
    final ids = selected.map((c) => c.id).whereType<int>().toList();
    if (ids.isEmpty) return;

    final chosen = await showModalBottomSheet<({bool clear, String? group})>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final groups = controller.groups;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  'Przypisz grupę (${ids.length} ${_cardsWord(ids.length)})',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: const Text('Bez grupy (wyczyść)'),
                onTap: () => Navigator.pop(ctx, (clear: true, group: null)),
              ),
              for (final g in groups)
                ListTile(
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: Color(g.colorValue),
                  ),
                  title: Text(g.name),
                  onTap: () => Navigator.pop(ctx, (clear: false, group: g.name)),
                ),
              if (groups.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Text(
                    'Nie masz jeszcze własnych grup — utwórz je w zakładce „Ustawienia”.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (chosen == null || !mounted) return;
    HapticFeedback.lightImpact();
    final updated = await controller.setCardsGroupBatch(
      ids,
      chosen.clear ? null : chosen.group,
    );
    if (!mounted) return;
    _exitSelectionMode();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          chosen.clear
              ? 'Usunięto grupę z $updated ${_cardsWord(updated)}.'
              : 'Przypisano $updated ${_cardsWord(updated)} do grupy „${chosen.group}”.',
        ),
      ),
    );
  }

  Future<void> _bulkToggleArchive(List<GiftCard> selected) async {
    final ids = selected.map((c) => c.id).whereType<int>().toList();
    if (ids.isEmpty) return;
    HapticFeedback.mediumImpact();
    final allArchived = selected.every((c) => c.isArchived);
    final nextArchived = !allArchived;
    final count = await controller.setCardsArchivedBatch(ids, nextArchived);
    if (!mounted) return;
    _exitSelectionMode();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextArchived
              ? 'Zarchiwizowano $count ${_cardsWord(count)}.'
              : 'Przywrócono $count ${_cardsWord(count)} z archiwum.',
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required List<GiftCard> selectedCards,
    required List<GiftCard> visibleCards,
    required bool allVisibleSelected,
    required int refreshCount,
  }) {
    if (_selectionMode) {
      return AppBar(
        leading: IconButton(
          tooltip: 'Zakończ zaznaczanie',
          icon: const Icon(Icons.close),
          onPressed: _exitSelectionMode,
        ),
        title: Text('Zaznaczono: ${selectedCards.length}'),
        actions: [
          IconButton(
            tooltip: allVisibleSelected
                ? 'Odznacz wszystkie'
                : 'Zaznacz wszystkie widoczne',
            icon: Icon(
              allVisibleSelected ? Icons.deselect : Icons.select_all,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (allVisibleSelected) {
                  _selectedIds.clear();
                } else {
                  for (final c in visibleCards) {
                    if (c.id != null) _selectedIds.add(c.id!);
                  }
                }
              });
            },
          ),
        ],
      );
    }

    if (_searchExpanded) {
      return AppBar(
        leading: IconButton(
          tooltip: 'Zamknij wyszukiwanie',
          icon: const Icon(Icons.arrow_back),
          onPressed: _closeSearch,
        ),
        title: TextField(
          controller: _searchCtrl,
          focusNode: _searchFocusNode,
          onChanged: controller.setSearchQuery,
          style: const TextStyle(color: Colors.white, fontSize: 16),
          cursorColor: Colors.white,
          decoration: const InputDecoration(
            hintText: 'Szukaj numeru, PIN-u, typu, grupy...',
            hintStyle: TextStyle(color: Colors.white60),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        actions: [
          if (_searchCtrl.text.isNotEmpty)
            IconButton(
              tooltip: 'Wyczyść',
              icon: const Icon(Icons.clear),
              onPressed: () {
                _searchCtrl.clear();
                controller.setSearchQuery('');
                setState(() {});
              },
            ),
        ],
      );
    }

    return AppBar(
      title: const Text('Zielony Portfel'),
      actions: [
        IconButton(
          tooltip: 'Szukaj kart',
          icon: const Icon(Icons.search),
          onPressed: _openSearch,
        ),
        IconButton(
          tooltip: 'Katalog produktów promocyjnych',
          icon: const Icon(Icons.shopping_bag_outlined),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ProductCatalogScreen(),
              ),
            );
          },
        ),
        IconButton(
          tooltip: 'Odśwież salda',
          icon: Badge(
            isLabelVisible: refreshCount > 0,
            label: Text('$refreshCount'),
            child: const Icon(Icons.sync),
          ),
          onPressed: () => _openBalanceRefreshMenu(context),
        ),
        PopupMenuButton<CardGroupingMode>(
          tooltip: 'Grupowanie',
          icon: const Icon(Icons.workspaces_outline),
          initialValue: controller.groupingMode,
          onSelected: (m) {
            HapticFeedback.selectionClick();
            controller.setGroupingMode(m);
          },
          itemBuilder: (_) => CardGroupingMode.values
              .map(
                (m) => PopupMenuItem(
                  value: m,
                  child: Row(
                    children: [
                      if (controller.groupingMode == m)
                        const Icon(Icons.check, size: 18)
                      else
                        const SizedBox(width: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Grupuj: ${m.label}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final grouped = controller.groupedFilteredCards;
        final visibleCards = controller.filteredCards;
        final activeCount = controller.activeCards.length;
        final activeVouchersCount = controller.activeVouchers.length;
        final activeGiftCardsCount = controller.activeGiftCards.length;
        final refreshCount = controller.cardsNeedingRefresh.length;
        final depletedCount = controller.unarchivedDepletedCards.length;
        final expiringSoon = controller.expiringSoonActiveCards;
        final expiringSoonBalance = controller.expiringSoonBalanceGrosze;
        final totalBalance = controller.totalKnownActiveBalanceGrosze;
        final unknownCount = controller.unknownBalanceActiveCount;
        final colors = AppColors.of(context);
        final screenWidth = MediaQuery.sizeOf(context).width;
        final isWide = screenWidth >= 600;

        final selectedCards =
            _selectionMode ? _resolveSelectedCards() : const <GiftCard>[];
        final allVisibleSelected = visibleCards.isNotEmpty &&
            visibleCards.every(
              (c) => c.id != null && _selectedIds.contains(c.id),
            );
        final allSelectedArchived =
            selectedCards.isNotEmpty && selectedCards.every((c) => c.isArchived);
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final wideTileExtent = (118.0 * textScale.clamp(1.0, 1.4));

        return PopScope(
          canPop: !_selectionMode && !_searchExpanded,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_selectionMode) {
              _exitSelectionMode();
            } else if (_searchExpanded) {
              _closeSearch();
            }
          },
          child: Scaffold(
          appBar: _buildAppBar(
            context,
            selectedCards: selectedCards,
            visibleCards: visibleCards,
            allVisibleSelected: allVisibleSelected,
            refreshCount: refreshCount,
          ),
          floatingActionButton: _selectionMode
              ? null
              : FloatingActionButton.extended(
                  heroTag: 'fab_cards',
                  onPressed: () => _showAddOptions(context),
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  icon: const Icon(Icons.add),
                  label: const Text('Dodaj'),
                ),
          bottomNavigationBar: _selectionMode
              ? Material(
                  elevation: 8,
                  color: Theme.of(context).colorScheme.surface,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _BulkActionButton(
                            icon: Icons.folder_outlined,
                            label: 'Grupa',
                            enabled: selectedCards.isNotEmpty,
                            onTap: () => _bulkAssignGroup(selectedCards),
                          ),
                          _BulkActionButton(
                            icon: Icons.sync,
                            label: 'Odśwież',
                            enabled: selectedCards
                                .any((c) => c.supportsBalanceRefresh),
                            onTap: () {
                              final toRefresh = selectedCards
                                  .where((c) => c.supportsBalanceRefresh)
                                  .toList();
                              _exitSelectionMode();
                              if (toRefresh.isEmpty) return;
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      WebViewQueueScreen.balanceRefresh(
                                    controller: controller,
                                    cards: toRefresh,
                                  ),
                                ),
                              );
                            },
                          ),
                          _BulkActionButton(
                            icon: Icons.qr_code_2,
                            label: 'Kasa',
                            enabled: selectedCards.isNotEmpty,
                            onTap: () {
                              final toPay = List<GiftCard>.of(selectedCards);
                              _exitSelectionMode();
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => CheckoutScreen(
                                    controller: controller,
                                    initialCards: toPay,
                                    title: 'Wybrane karty (${toPay.length})',
                                  ),
                                ),
                              );
                            },
                          ),
                          _BulkActionButton(
                            icon: allSelectedArchived
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                            label:
                                allSelectedArchived ? 'Przywróć' : 'Archiwizuj',
                            enabled: selectedCards.isNotEmpty,
                            onTap: () => _bulkToggleArchive(selectedCards),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : null,
          body: controller.isLoading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: controller.reloadAll,
                  child: CustomScrollView(
                    slivers: [
                      // Compact Hero summary card (hidden while typing in search for max results room)
                      if (!_searchExpanded)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: colors.isDark
                                      ? const [
                                          Color(0xFF0E492D),
                                          Color(0xFF0A2E20),
                                        ]
                                      : const [
                                          Color(0xFF006D3A),
                                          Color(0xFF009B52),
                                        ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(20),
                                border: colors.isDark
                                    ? Border.all(
                                        color: const Color(0xFF2ED47E)
                                            .withValues(alpha: 0.25),
                                      )
                                    : null,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF006837).withValues(
                                      alpha: colors.isDark ? 0.25 : 0.20,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.fromLTRB(18, 15, 18, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Text(
                                        'Łączne aktywne saldo',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const Spacer(),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          activeVouchersCount > 0
                                              ? (activeGiftCardsCount > 0
                                                  ? '$activeGiftCardsCount ${_cardsNomWord(activeGiftCardsCount)} • $activeVouchersCount ${_vouchersWord(activeVouchersCount)}'
                                                  : '$activeVouchersCount ${_vouchersWord(activeVouchersCount)}')
                                              : '$activeCount aktywnych',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        AppFormatters.grosze(totalBalance),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 30,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.6,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      if (unknownCount > 0 ||
                                          refreshCount > 0) ...[
                                        const SizedBox(width: 10),
                                        Flexible(
                                          child: Align(
                                            alignment: Alignment.centerRight,
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              onTap: () =>
                                                  _openBalanceRefreshMenu(
                                                context,
                                              ),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                ),
                                                child: Text(
                                                  [
                                                    if (unknownCount > 0)
                                                      '$unknownCount nieznane',
                                                    if (refreshCount > 0)
                                                      '$refreshCount do odśw.',
                                                  ].join(' • '),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.tonalIcon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor:
                                                const Color(0xFF006837),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 10,
                                            ),
                                          ),
                                          onPressed: activeCount == 0
                                              ? null
                                              : () {
                                                  Navigator.of(context).push(
                                                    MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          PaymentPlannerScreen(
                                                        controller: controller,
                                                      ),
                                                    ),
                                                  );
                                                },
                                          icon: const Icon(
                                            Icons.calculate_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('Dobierz karty'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white54,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                        ),
                                        onPressed: activeCount == 0
                                            ? null
                                            : () {
                                                Navigator.of(context).push(
                                                  MaterialPageRoute<void>(
                                                    builder: (_) =>
                                                        CheckoutScreen(
                                                      controller: controller,
                                                      initialCards: controller
                                                          .activeCards,
                                                      title:
                                                          'Płatność przy kasie',
                                                    ),
                                                  ),
                                                );
                                              },
                                        icon: const Icon(
                                          Icons.qr_code_2,
                                          size: 18,
                                        ),
                                        label: const Text('Kasa'),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white54,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                        ),
                                        onPressed: () =>
                                            _openBalanceRefreshMenu(context),
                                        icon: const Icon(Icons.sync, size: 18),
                                        label: const Text('Salda'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                      // Expiring soon warning banner (always visible even when categories are collapsed!)
                      if (expiringSoon.isNotEmpty && !_searchExpanded)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                            child: _ExpiringSoonBanner(
                              cards: expiringSoon,
                              totalBalanceGrosze: expiringSoonBalance,
                              onOpenCheckout: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CheckoutScreen(
                                      controller: controller,
                                      initialCards: expiringSoon,
                                      title: 'Wygasają wkrótce (≤ 14 dni)',
                                    ),
                                  ),
                                );
                              },
                              onOpenPlanner: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PaymentPlannerScreen(
                                      controller: controller,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),

                      // Filter chips bar
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                          child: SizedBox(
                            height: 38,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: CardFilterMode.values.map((mode) {
                                final selected = controller.filterMode == mode;
                                final label = switch (mode) {
                                  CardFilterMode.vouchers
                                      when activeVouchersCount > 0 =>
                                    '${mode.label} ($activeVouchersCount)',
                                  CardFilterMode.needsRefresh
                                      when refreshCount > 0 =>
                                    '${mode.label} ($refreshCount)',
                                  CardFilterMode.depleted
                                      when depletedCount > 0 =>
                                    '${mode.label} ($depletedCount)',
                                  _ => mode.label,
                                };
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: FilterChip(
                                    label: Text(label),
                                    selected: selected,
                                    onSelected: (_) {
                                      HapticFeedback.selectionClick();
                                      if (_selectionMode) {
                                        _exitSelectionMode();
                                      }
                                      controller.setFilterMode(mode);
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),

                      // One-tap "Archiwizuj wszystkie 0,00 zł" bar on the Depleted tab
                      if (controller.filterMode == CardFilterMode.depleted &&
                          depletedCount > 0 &&
                          !_selectionMode)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                            child: Card(
                              color: colors.subtleSurface,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.archive_outlined,
                                      color: colors.accentText,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Zużyte karty (0,00 zł): $depletedCount',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    FilledButton.tonalIcon(
                                      onPressed: _archiveDepletedOneTap,
                                      icon: const Icon(
                                        Icons.done_all,
                                        size: 17,
                                      ),
                                      label: const Text('Archiwizuj wszystkie'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Contextual empty states or grouped cards
                      if (visibleCards.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _ContextualEmptyState(
                            filterMode: controller.filterMode,
                            searchQuery: controller.searchQuery,
                          ),
                        )
                      else ...[
                        // Compact toolbar: Sort + Select + Collapse/Expand all
                        SliverToBoxAdapter(
                          child: Builder(
                            builder: (context) {
                              final groupKeys = grouped.keys.toList();
                              final canCollapse =
                                  controller.searchQuery.trim().isEmpty;
                              final allCollapsed = canCollapse &&
                                  controller.areAllGroupsCollapsed(groupKeys);
                              return Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 0, 12, 4),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      PopupMenuButton<CardSortMode>(
                                        tooltip: 'Sortowanie kart',
                                        initialValue: controller.sortMode,
                                        onSelected: (m) {
                                          HapticFeedback.selectionClick();
                                          controller.setSortMode(m);
                                        },
                                        itemBuilder: (_) => CardSortMode.values
                                            .map(
                                              (m) => PopupMenuItem(
                                                value: m,
                                                child: Row(
                                                  children: [
                                                    if (controller.sortMode ==
                                                        m)
                                                      const Icon(
                                                        Icons.check,
                                                        size: 18,
                                                      )
                                                    else
                                                      const SizedBox(width: 18),
                                                    const SizedBox(width: 8),
                                                    Flexible(
                                                      child: Text(
                                                        m.label,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            )
                                            .toList(),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.subtleSurface,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: colors.border,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.sort,
                                                size: 16,
                                                color: colors.accentText,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Sortuj: ${controller.sortMode.shortLabel}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: colors.accentText,
                                                ),
                                              ),
                                              Icon(
                                                Icons.arrow_drop_down,
                                                size: 17,
                                                color: colors.accentText,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!_selectionMode)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                          ),
                                          onPressed: _toggleSelectionMode,
                                          icon: const Icon(
                                            Icons.checklist,
                                            size: 17,
                                          ),
                                          label: const Text(
                                            'Zaznacz',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                        ),
                                      if (canCollapse && groupKeys.isNotEmpty)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                          ),
                                          onPressed: () {
                                            HapticFeedback.selectionClick();
                                            controller.setAllGroupsCollapsed(
                                              groupKeys,
                                              !allCollapsed,
                                            );
                                          },
                                          icon: Icon(
                                            allCollapsed
                                                ? Icons.unfold_more
                                                : Icons.unfold_less,
                                            size: 18,
                                          ),
                                          label: Text(
                                            allCollapsed
                                                ? 'Pokaż wszystkie'
                                                : 'Schowaj wszystkie',
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        for (final entry in grouped.entries) ...[
                          SliverToBoxAdapter(
                            child: _GroupHeader(
                              title: entry.key,
                              cards: entry.value,
                              isCollapsed:
                                  controller.isGroupCollapsed(entry.key),
                              canToggle: controller.searchQuery.trim().isEmpty,
                              onToggleCollapse: () {
                                HapticFeedback.selectionClick();
                                controller.toggleGroupCollapsed(entry.key);
                              },
                              onPayGroup: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CheckoutScreen(
                                      controller: controller,
                                      initialCards: entry.value,
                                      title: entry.key,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          if (!controller.isGroupCollapsed(entry.key))
                            SliverPadding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              sliver: isWide
                                  ? SliverGrid.builder(
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 2,
                                        mainAxisSpacing: 10,
                                        crossAxisSpacing: 10,
                                        mainAxisExtent: wideTileExtent,
                                      ),
                                      itemCount: entry.value.length,
                                      itemBuilder: (context, index) =>
                                          _buildCardTile(
                                        context,
                                        entry.key,
                                        entry.value,
                                        entry.value[index],
                                      ),
                                    )
                                  : SliverList.separated(
                                      itemCount: entry.value.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 9),
                                      itemBuilder: (context, index) =>
                                          _buildCardTile(
                                        context,
                                        entry.key,
                                        entry.value,
                                        entry.value[index],
                                      ),
                                    ),
                            ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: controller.isGroupCollapsed(entry.key)
                                  ? 6
                                  : 12,
                            ),
                          ),
                        ],
                      ],

                      const SliverToBoxAdapter(child: SizedBox(height: 84)),
                    ],
                  ),
                ),
          ),
        );
      },
    );
  }

  Widget _buildCardTile(
    BuildContext context,
    String groupTitle,
    List<GiftCard> groupCards,
    GiftCard card,
  ) {
    final isSelected = card.id != null && _selectedIds.contains(card.id);
    return _GiftCardTile(
      card: card,
      selectionMode: _selectionMode,
      isSelected: isSelected,
      onLongPress: card.id == null ? null : () => _enterSelectionWith(card.id!),
      onTap: () {
        if (_selectionMode && card.id != null) {
          _toggleCardSelected(card.id!);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CheckoutScreen(
              controller: controller,
              initialCards: groupCards,
              initialCardId: card.id,
              title: groupTitle,
            ),
          ),
        );
      },
      onOpenDetails: () {
        if (_selectionMode && card.id != null) {
          _toggleCardSelected(card.id!);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CardDetailScreen(
              controller: controller,
              cardId: card.id!,
            ),
          ),
        );
      },
    );
  }

  void _showAddOptions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.credit_card, color: Color(0xFF006837)),
              title: const Text('Dodaj kartę Żabka'),
              subtitle: const Text('Numer karty i 4-cyfrowy PIN'),
              onTap: () {
                Navigator.pop(ctx);
                showAddManualCardSheet(context, controller);
              },
            ),
            ListTile(
              leading: const Icon(Icons.local_offer, color: Color(0xFF004B93)),
              title: const Text('Dodaj bon rabatowy'),
              subtitle: const Text('Kod bonu lub treść e-maila, bez PIN-u'),
              onTap: () {
                Navigator.pop(ctx);
                showAddVoucherSheet(context, controller);
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading:
                  const Icon(Icons.sports_esports, color: Color(0xFF00838F)),
              title: const Text('Dodaj kody Gamingcards'),
              subtitle: const Text('gaming.zabka.pl'),
              onTap: () {
                Navigator.pop(ctx);
                showBulkAddPromoCodesSheet(
                  context,
                  controller,
                  initialCampaign: PromoCampaign.gamingZabka,
                );
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.bakery_dining, color: Color(0xFF1565C0)),
              title: const Text('Dodaj kody 7Days'),
              subtitle: const Text('gameticon.com/mondelez'),
              onTap: () {
                Navigator.pop(ctx);
                showBulkAddPromoCodesSheet(
                  context,
                  controller,
                  initialCampaign: PromoCampaign.sevenDaysGameticon,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.local_pizza, color: Color(0xFF004B93)),
              title: const Text('Dodaj kody Pepsi Graj o Szamę'),
              subtitle: const Text('Kody spod zawleczek (joy-pepsico.eu)'),
              onTap: () {
                Navigator.pop(ctx);
                showBulkAddPromoCodesSheet(
                  context,
                  controller,
                  initialCampaign: PromoCampaign.pepsiGrajOSzame,
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _openBalanceRefreshMenu(BuildContext context) {
    final flagged =
        controller.buildBalanceRefreshQueue(onlyFlaggedOrUnknown: true);
    final allActive =
        controller.buildBalanceRefreshQueue(onlyFlaggedOrUnknown: false);

    if (allActive.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Brak kart do odświeżenia.')),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Odśwież salda',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Aplikacja wpisuje numer i PIN na zabka.pl — wystarczy potwierdzić weryfikację.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.priority_high, color: Colors.orange),
              title: Text('Tylko użyte i nieznane (${flagged.length})'),
              enabled: flagged.isNotEmpty,
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WebViewQueueScreen.balanceRefresh(
                      controller: controller,
                      cards: flagged,
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.sync, color: Color(0xFF006837)),
              title: Text('Wszystkie aktywne karty (${allActive.length})'),
              subtitle: const Text('Od najdawniej sprawdzanych'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WebViewQueueScreen.balanceRefresh(
                      controller: controller,
                      cards: allActive,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  static String _cardsWord(int count) {
    if (count == 1) return 'kartę';
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)) {
      return 'karty';
    }
    return 'kart';
  }

  static String _cardsNomWord(int count) {
    if (count == 1) return 'karta';
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)) {
      return 'karty';
    }
    return 'kart';
  }

  static String _vouchersWord(int count) {
    if (count == 1) return 'bon';
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)) {
      return 'bony';
    }
    return 'bonów';
  }
}

class _ContextualEmptyState extends StatelessWidget {
  const _ContextualEmptyState({
    required this.filterMode,
    required this.searchQuery,
  });

  final CardFilterMode filterMode;
  final String searchQuery;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final q = searchQuery.trim();

    final ({IconData icon, Color iconColor, String title, String subtitle}) spec;
    if (q.isNotEmpty) {
      spec = (
        icon: Icons.search_off_rounded,
        iconColor: colors.mutedText,
        title: 'Brak wyników dla „$q”',
        subtitle: 'Sprawdź pisownię lub zmień filtr.',
      );
    } else {
      spec = switch (filterMode) {
        CardFilterMode.vouchers => (
            icon: Icons.local_offer_outlined,
            iconColor: colors.mutedText,
            title: 'Brak aktywnych bonów',
            subtitle:
                'Dodaj bon przyciskiem „Dodaj” albo odbierz kody w zakładce „Kody”.',
          ),
        CardFilterMode.needsRefresh => (
            icon: Icons.check_circle_outline_rounded,
            iconColor: colors.accentText,
            title: 'Wszystkie salda są aktualne',
            subtitle: 'Żadna karta nie czeka na sprawdzenie.',
          ),
        CardFilterMode.depleted => (
            icon: Icons.inventory_2_outlined,
            iconColor: colors.accentText,
            title: 'Brak zużytych kart 0,00 zł',
            subtitle: 'Wszystkie zużyte karty są już w archiwum.',
          ),
        CardFilterMode.archived => (
            icon: Icons.archive_outlined,
            iconColor: colors.mutedText,
            title: 'Archiwum jest puste',
            subtitle: 'Tu trafiają zarchiwizowane karty i bony.',
          ),
        _ => (
            icon: Icons.credit_card_off_outlined,
            iconColor: colors.mutedText,
            title: 'Brak kart w tym widoku',
            subtitle: 'Dodaj kartę lub bon przyciskiem „Dodaj”.',
          ),
      };
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: spec.iconColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(spec.icon, size: 36, color: spec.iconColor),
            ),
            const SizedBox(height: 14),
            Text(
              spec.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              spec.subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.mutedText, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpiringSoonBanner extends StatelessWidget {
  const _ExpiringSoonBanner({
    required this.cards,
    required this.totalBalanceGrosze,
    required this.onOpenCheckout,
    required this.onOpenPlanner,
  });

  final List<GiftCard> cards;
  final int totalBalanceGrosze;
  final VoidCallback onOpenCheckout;
  final VoidCallback onOpenPlanner;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final soonest = cards.first;
    final count = cards.length;
    final mod100 = count % 100;
    final mod10 = count % 10;
    final allVouchers = cards.every((c) => c.isVoucher);
    final noun = allVouchers
        ? (count == 1
            ? '1 bon'
            : (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)
                ? '$count bony'
                : '$count bonów'))
        : (count == 1
            ? '1 karta'
            : (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)
                ? '$count karty'
                : '$count kart'));

    return Card(
      color: colors.warningSurface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: colors.warningText,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Wygasają wkrótce: $noun (${AppFormatters.grosze(totalBalanceGrosze)})',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: colors.warningText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              () {
                final days = soonest.daysUntilExpiry;
                final urgency = switch (days) {
                  0 => 'dzisiaj!',
                  1 => 'jutro',
                  int d when d > 1 => 'za $d dni',
                  _ => '≤ 14 dni',
                };
                return 'Najbliższy termin: ${AppFormatters.date(soonest.expiresAt)} ($urgency)';
              }(),
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: onOpenCheckout,
                  icon: const Icon(Icons.qr_code_2, size: 16),
                  label: const Text(
                    'Użyj w Kasie',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: onOpenPlanner,
                  icon: const Icon(Icons.calculate_outlined, size: 16),
                  label: const Text(
                    'Dobierz',
                    style: TextStyle(fontSize: 12),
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

class _BulkActionButton extends StatelessWidget {
  const _BulkActionButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color =
        enabled ? scheme.primary : scheme.onSurface.withValues(alpha: 0.35);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.cards,
    required this.isCollapsed,
    required this.canToggle,
    required this.onToggleCollapse,
    required this.onPayGroup,
  });

  final String title;
  final List<GiftCard> cards;
  final bool isCollapsed;
  final bool canToggle;
  final VoidCallback onToggleCollapse;
  final VoidCallback onPayGroup;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final sumGrosze = cards.fold<int>(
      0,
      (acc, c) =>
          acc +
          (c.balanceGrosze != null && c.balanceGrosze! > 0
              ? c.balanceGrosze!
              : 0),
    );
    final dotBase = cards.isNotEmpty
        ? ZabkaCardProfiles.colorFor(
            cards.first.profileId,
            cards.first.productScope,
            isVoucher: cards.first.isVoucher,
          )
        : colors.accentText;
    final dotColor = colors.isDark
        ? Color.lerp(dotBase, Colors.white, 0.35)!
        : dotBase;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, isCollapsed ? 2 : 8, 16, 4),
      child: Material(
        color: isCollapsed ? colors.subtleSurface : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: isCollapsed
              ? BorderSide(color: colors.border)
              : BorderSide.none,
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: canToggle ? onToggleCollapse : null,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isCollapsed ? 10 : 4,
                    vertical: isCollapsed ? 10 : 6,
                  ),
                  child: Row(
                    children: [
                      if (canToggle) ...[
                        AnimatedRotation(
                          turns: isCollapsed ? -0.25 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          child: Icon(
                            Icons.expand_more,
                            size: 20,
                            color: colors.mutedText,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$title (${cards.length}) • ${AppFormatters.grosze(sumGrosze)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: onPayGroup,
              icon: const Icon(Icons.qr_code_2, size: 17),
              label: const Text('Płać grupą'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GiftCardTile extends StatelessWidget {
  const _GiftCardTile({
    required this.card,
    required this.onTap,
    required this.onOpenDetails,
    this.selectionMode = false,
    this.isSelected = false,
    this.onLongPress,
  });

  final GiftCard card;
  final VoidCallback onTap;
  final VoidCallback onOpenDetails;
  final bool selectionMode;
  final bool isSelected;
  final VoidCallback? onLongPress;

  String _maskedCardNumber() {
    final digits = card.cardNumber.replaceAll(RegExp(r'\s+'), '');
    if (digits.length <= 4) return digits;
    return '•••• ${digits.substring(digits.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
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
    final displayAccent = colors.isDark
        ? Color.lerp(accent, Colors.white, 0.35)!
        : accent;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isSelected ? scheme.primary : colors.border,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left profile accent stripe
              Container(
                width: 4.5,
                color: card.isDepleted
                    ? colors.mutedText.withValues(alpha: 0.35)
                    : displayAccent,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 11, 8, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (selectionMode) ...[
                            Checkbox(
                              value: isSelected,
                              onChanged: (_) => onTap(),
                              visualDensity: VisualDensity.compact,
                            ),
                            const SizedBox(width: 2),
                          ] else ...[
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: displayAccent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(icon, color: displayAccent, size: 21),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        card.displayType,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (card.customGroup != null &&
                                        card.customGroup!.isNotEmpty) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.subtleSurface,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          card.customGroup!,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  card.isVoucher
                                      ? 'Kod: ${card.formattedCardNumber}'
                                      : '${_maskedCardNumber()}  •  PIN ${card.pin}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFamily:
                                        card.isVoucher ? 'monospace' : null,
                                    fontWeight: card.isVoucher
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: colors.mutedText,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 3,
                                  children: [
                                    if (card.isVoucher)
                                      _MicroBadge(
                                        label: 'BON • Jednorazowy',
                                        textColor: displayAccent,
                                        bgColor: displayAccent.withValues(
                                          alpha: 0.14,
                                        ),
                                      ),
                                    if (card.balanceIsEstimated)
                                      _MicroBadge(
                                        label: 'Szacowane',
                                        textColor: colors.warningText,
                                        bgColor: colors.warningSurface,
                                      ),
                                    if (card.needsRefresh)
                                      _MicroBadge(
                                        label: 'Do odświeżenia',
                                        textColor: colors.warningText,
                                        bgColor: colors.warningSurface,
                                      ),
                                    if (card.expiresAt != null)
                                      _MicroBadge(
                                        label: () {
                                          final days = card.daysUntilExpiry;
                                          if (card.isExpired) {
                                            return 'Wygasła (${AppFormatters.date(card.expiresAt)})';
                                          }
                                          if (days == 0) {
                                            return 'Wygasa dzisiaj!';
                                          }
                                          if (days == 1) {
                                            return 'Wygasa jutro';
                                          }
                                          return 'Do ${AppFormatters.date(card.expiresAt)}';
                                        }(),
                                        textColor: card.isExpired
                                            ? colors.dangerText
                                            : (card.isExpiringSoon
                                                ? colors.warningText
                                                : colors.mutedText),
                                        bgColor: card.isExpired
                                            ? colors.dangerSurface
                                            : (card.isExpiringSoon
                                                ? colors.warningSurface
                                                : colors.subtleSurface),
                                      ),
                                    if (card.isArchived)
                                      _MicroBadge(
                                        label: 'Archiwum',
                                        textColor: colors.mutedText,
                                        bgColor: colors.subtleSurface,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                card.formattedBalance,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: card.isDepleted
                                      ? colors.mutedText
                                      : colors.accentText,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (!selectionMode)
                                IconButton(
                                  tooltip: 'Szczegóły i historia',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  icon: Icon(
                                    Icons.chevron_right,
                                    color: colors.mutedText,
                                  ),
                                  onPressed: onOpenDetails,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MicroBadge extends StatelessWidget {
  const _MicroBadge({
    required this.label,
    required this.textColor,
    required this.bgColor,
  });

  final String label;
  final Color textColor;
  final Color bgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}
