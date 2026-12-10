import 'package:flutter/material.dart';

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

class CardsScreen extends StatelessWidget {
  const CardsScreen({super.key, required this.controller});

  final WalletController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final grouped = controller.groupedFilteredCards;
        final activeCount = controller.activeCards.length;
        final refreshCount = controller.cardsNeedingRefresh.length;
        final totalBalance = controller.totalKnownActiveBalanceGrosze;
        final unknownCount = controller.unknownBalanceActiveCount;
        final colors = AppColors.of(context);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Zielony Portfel'),
            actions: [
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
                tooltip: 'Dobierz karty do kwoty',
                icon: const Icon(Icons.calculate_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PaymentPlannerScreen(controller: controller),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: 'Odśwież salda (kolejka WebView)',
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
                onSelected: controller.setGroupingMode,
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
                            Text('Grupuj: ${m.label}'),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'fab_cards',
            onPressed: () => _showAddOptions(context),
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            icon: const Icon(Icons.add),
            label: const Text('Dodaj'),
          ),
          body: controller.isLoading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: controller.reloadAll,
                  child: CustomScrollView(
                    slivers: [
                      // Hero summary card
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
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
                              borderRadius: BorderRadius.circular(22),
                              border: colors.isDark
                                  ? Border.all(
                                      color: const Color(0xFF2ED47E)
                                          .withValues(alpha: 0.25),
                                    )
                                  : null,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF006837).withValues(
                                    alpha: colors.isDark ? 0.25 : 0.22,
                                  ),
                                  blurRadius: 18,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      'Łączne aktywne saldo',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.white.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '$activeCount aktywnych',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  AppFormatters.grosze(totalBalance),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                                if (unknownCount > 0 || refreshCount > 0) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    [
                                      if (unknownCount > 0)
                                        '$unknownCount bez sprawdzonego salda',
                                      if (refreshCount > 0)
                                        '$refreshCount do odświeżenia po kasie',
                                    ].join('  •  '),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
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
                                            vertical: 12,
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
                                          vertical: 12,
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
                                                    initialCards:
                                                        controller.activeCards,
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
                                          vertical: 12,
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

                      // Search + filter bar
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: Column(
                            children: [
                              TextField(
                                onChanged: controller.setSearchQuery,
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.search),
                                  hintText:
                                      'Szukaj numeru, PIN-u, typu, grupy lub notatki...',
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 38,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: CardFilterMode.values.map((mode) {
                                    final selected =
                                        controller.filterMode == mode;
                                    final label = mode ==
                                                CardFilterMode.needsRefresh &&
                                            refreshCount > 0
                                        ? '${mode.label} ($refreshCount)'
                                        : mode.label;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: FilterChip(
                                        label: Text(label),
                                        selected: selected,
                                        onSelected: (_) =>
                                            controller.setFilterMode(mode),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Cards list grouped
                      if (controller.filteredCards.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.credit_card_off_outlined,
                                    size: 56,
                                    color: Colors.grey.shade400,
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Brak kart w tym widoku',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Dodaj kartę ręcznie albo wklej kody promocyjne przyciskiem „Dodaj”.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: colors.mutedText),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        for (final entry in grouped.entries) ...[
                          SliverToBoxAdapter(
                            child: _GroupHeader(
                              title: entry.key,
                              cards: entry.value,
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
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList.separated(
                              itemCount: entry.value.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final card = entry.value[index];
                                return _GiftCardTile(
                                  card: card,
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => CheckoutScreen(
                                          controller: controller,
                                          initialCards: entry.value,
                                          initialCardId: card.id,
                                          title: entry.key,
                                        ),
                                      ),
                                    );
                                  },
                                  onOpenDetails: () {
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
                              },
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 12)),
                        ],

                      const SliverToBoxAdapter(child: SizedBox(height: 84)),
                    ],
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
              title: const Text('Dodaj gotową kartę Żabka'),
              subtitle: const Text('Numer karty + 4-cyfrowy PIN'),
              onTap: () {
                Navigator.pop(ctx);
                showAddManualCardSheet(context, controller);
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.sports_esports, color: Color(0xFF00838F)),
              title: const Text('Wklej kody Gamingcards (auto)'),
              subtitle: const Text('gaming.zabka.pl/gamingcards/'),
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
              title: const Text('Wklej kody 7Days (Gameticon)'),
              subtitle: const Text('gameticon.com/mondelez/'),
              onTap: () {
                Navigator.pop(ctx);
                showBulkAddPromoCodesSheet(
                  context,
                  controller,
                  initialCampaign: PromoCampaign.sevenDaysGameticon,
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
                'Odświeżanie sald (zabka.pl)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Otworzy kolejkę w WebView. Aplikacja wpisuje numer i PIN, a Ty potwierdzasz Turnstile.',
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
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.cards,
    required this.onPayGroup,
  });

  final String title;
  final List<GiftCard> cards;
  final VoidCallback onPayGroup;

  @override
  Widget build(BuildContext context) {
    final sumGrosze = cards.fold<int>(
      0,
      (acc, c) => acc + (c.balanceGrosze != null && c.balanceGrosze! > 0 ? c.balanceGrosze! : 0),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$title (${cards.length}) • ${AppFormatters.grosze(sumGrosze)}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onPayGroup,
            icon: const Icon(Icons.qr_code_2, size: 17),
            label: const Text('Płać grupą'),
          ),
        ],
      ),
    );
  }
}

class _GiftCardTile extends StatelessWidget {
  const _GiftCardTile({
    required this.card,
    required this.onTap,
    required this.onOpenDetails,
  });

  final GiftCard card;
  final VoidCallback onTap;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final accent = ZabkaCardProfiles.colorFor(card.profileId, card.productScope);
    final icon = ZabkaCardProfiles.iconFor(card.profileId, card.productScope);
    final displayAccent = colors.isDark
        ? Color.lerp(accent, Colors.white, 0.35)!
        : accent;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: displayAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: displayAccent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            card.displayType,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (card.customGroup != null &&
                            card.customGroup!.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.subtleSurface,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              card.customGroup!,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${card.formattedCardNumber}  •  PIN ${card.pin}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.mutedText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (card.needsRefresh)
                          Text(
                            'Do odświeżenia',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.warningText,
                            ),
                          ),
                        if (card.expiresAt != null)
                          Text(
                            'Do ${AppFormatters.date(card.expiresAt)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: card.isExpired
                                  ? colors.dangerText
                                  : (card.isExpiringSoon
                                      ? colors.warningText
                                      : colors.mutedText),
                              fontWeight: card.isExpiringSoon || card.isExpired
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                            ),
                          ),
                        if (card.isArchived)
                          Text(
                            'Archiwum',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.mutedText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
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
                    ),
                  ),
                  IconButton(
                    tooltip: 'Szczegóły i historia',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.chevron_right, color: colors.mutedText),
                    onPressed: onOpenDetails,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
