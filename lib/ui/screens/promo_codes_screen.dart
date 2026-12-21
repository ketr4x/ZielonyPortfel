import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/promo_code.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/add_card_sheet.dart';
import 'webview_queue_screen.dart';

class PromoCodesScreen extends StatefulWidget {
  const PromoCodesScreen({super.key, required this.controller});

  final WalletController controller;

  @override
  State<PromoCodesScreen> createState() => _PromoCodesScreenState();
}

class _PromoCodesScreenState extends State<PromoCodesScreen> {
  PromoCampaign? _campaignFilter;
  PromoCodeStatus? _statusFilter;
  bool _searchExpanded = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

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
    setState(() {
      _searchQuery = '';
      _searchExpanded = false;
    });
  }

  Future<void> _confirmDeletePromoCode(
    BuildContext context,
    PromoCode code,
  ) async {
    if (code.id == null) return;
    if (code.isExhausted || code.status == PromoCodeStatus.noWin) {
      await widget.controller.deletePromoCode(code.id!);
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usunąć kod?'),
        content: Text(
          'Usunąć kod „${code.code}” (${code.status.label}) z listy?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await widget.controller.deletePromoCode(code.id!);
    }
  }

  Future<void> _confirmDeleteExhausted(
    BuildContext context,
    int exhaustedCount,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usunąć odrzucone kody?'),
        content: Text(
          'Trwale usunąć $exhaustedCount odrzuconych kodów, które nie zadziałały w żadnej promocji?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Usuń odrzucone'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;
    final removed = await widget.controller.deleteAllExhaustedPromoCodes();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Usunięto $removed odrzuconych kodów.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final gamingPending = ctrl.pendingCodesFor(PromoCampaign.gamingZabka);
        final sevenDaysPending =
            ctrl.pendingCodesFor(PromoCampaign.sevenDaysGameticon);
        final pepsiPending =
            ctrl.pendingCodesFor(PromoCampaign.pepsiGrajOSzame);
        final gamingMovableCount = ctrl
            .movableInvalidCodes(
              fromCampaign: PromoCampaign.gamingZabka,
              toCampaign: PromoCampaign.sevenDaysGameticon,
            )
            .length;
        final sevenDaysMovableCount = ctrl
            .movableInvalidCodes(
              fromCampaign: PromoCampaign.sevenDaysGameticon,
              toCampaign: PromoCampaign.gamingZabka,
            )
            .length;
        final exhaustedCount = ctrl.exhaustedPromoCodes.length;
        final queueState = ctrl.gamingQueue;
        final colors = AppColors.of(context);
        final q = _searchQuery.trim().toLowerCase();

        final campaignCounts = <PromoCampaign, int>{};
        final statusCounts = <PromoCodeStatus, int>{};
        for (final code in ctrl.promoCodes) {
          campaignCounts[code.campaign] =
              (campaignCounts[code.campaign] ?? 0) + 1;
          if (_campaignFilter == null || code.campaign == _campaignFilter) {
            statusCounts[code.status] = (statusCounts[code.status] ?? 0) + 1;
          }
        }

        final filtered = ctrl.promoCodes.where((code) {
          if (_campaignFilter != null && code.campaign != _campaignFilter) {
            return false;
          }
          if (_statusFilter != null && code.status != _statusFilter) {
            return false;
          }
          if (q.isNotEmpty) {
            return code.code.toLowerCase().contains(q) ||
                code.campaign.label.toLowerCase().contains(q) ||
                (code.accessPin?.toLowerCase().contains(q) ?? false) ||
                (code.lastError?.toLowerCase().contains(q) ?? false);
          }
          return true;
        }).toList();

        return PopScope(
          canPop: !_searchExpanded,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _searchExpanded) _closeSearch();
          },
          child: Scaffold(
            appBar: _searchExpanded
                ? AppBar(
                    leading: IconButton(
                      tooltip: 'Zamknij wyszukiwanie',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: _closeSearch,
                    ),
                    title: TextField(
                      controller: _searchCtrl,
                      focusNode: _searchFocusNode,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                      cursorColor: Colors.white,
                      decoration: const InputDecoration(
                        hintText: 'Szukaj kodu, PIN-u lub błędu...',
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
                            setState(() => _searchQuery = '');
                          },
                        ),
                    ],
                  )
                : AppBar(
                    title: const Text('Kody promocyjne'),
                    actions: [
                      IconButton(
                        tooltip: 'Szukaj kodów',
                        icon: const Icon(Icons.search),
                        onPressed: _openSearch,
                      ),
                    ],
                  ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'fab_promo_codes',
            onPressed: () => showBulkAddPromoCodesSheet(context, ctrl),
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            icon: const Icon(Icons.playlist_add),
            label: const Text('Wklej kody'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
            children: [
              // Action cards for campaign queues (hidden while searching so matches appear immediately)
              if (!_searchExpanded) ...[
                Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.sports_esports,
                            color: Color(0xFF00838F),
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Gamingcards',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Text(
                            '${gamingPending.length} do aktywacji',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.mutedText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ctrl.settings.defaultAccessPin.isNotEmpty
                            ? 'PIN dostępu: ${ctrl.settings.defaultAccessPin}'
                            : 'Ustaw 6-cyfrowy PIN dostępu w Ustawieniach przed pierwszą aktywacją.',
                        style: TextStyle(
                          fontSize: 12,
                          color: ctrl.settings.defaultAccessPin.isNotEmpty
                              ? colors.mutedText
                              : colors.warningText,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (queueState.isRunning) ...[
                        LinearProgressIndicator(
                          value: queueState.total > 0
                              ? queueState.processed / queueState.total
                              : null,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          queueState.statusMessage ?? '',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: ctrl.stopGamingcardsQueue,
                          icon: const Icon(Icons.stop),
                          label: const Text('Zatrzymaj kolejkę'),
                        ),
                      ] else ...[
                        FilledButton.icon(
                          onPressed: gamingPending.isEmpty
                              ? null
                              : () => _startGamingQueue(context, gamingPending),
                          icon: const Icon(Icons.play_arrow),
                          label: Text(
                            'Aktywuj Gamingcards (${gamingPending.length})',
                          ),
                        ),
                        if (queueState.statusMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            queueState.statusMessage!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: queueState.lockedOut
                                  ? colors.dangerText
                                  : Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ],
                      if (queueState.logs.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colors.monoSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: queueState.logs
                                .reversed
                                .take(4)
                                .map(
                                  (line) => Text(
                                    line,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.bakery_dining,
                            color: Color(0xFF1565C0),
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              '7Days (Gameticon)',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Text(
                            '${sevenDaysPending.length} do wymiany',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.mutedText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Wpisuje kod na gameticon.com i zapisuje otrzymaną kartę z PIN-em.',
                        style: TextStyle(fontSize: 12, color: colors.mutedText),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: sevenDaysPending.isEmpty
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        WebViewQueueScreen.sevenDaysRedeem(
                                      controller: ctrl,
                                      promoCodes: sevenDaysPending,
                                    ),
                                  ),
                                );
                              },
                        icon: const Icon(Icons.open_in_browser),
                        label: Text(
                          'Wymień kody 7Days (${sevenDaysPending.length})',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildPepsiGrajOSzameCard(
                context: context,
                ctrl: ctrl,
                pepsiPending: pepsiPending,
                colors: colors,
              ),
              const SizedBox(height: 14),

              if (gamingMovableCount > 0 ||
                  sevenDaysMovableCount > 0 ||
                  exhaustedCount > 0) ...[
                Card(
                  color: colors.warningSurface,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.swap_horiz,
                              color: colors.warningText,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Błędne kody — możesz spróbować w drugiej promocji:',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (gamingMovableCount > 0)
                              FilledButton.tonalIcon(
                                onPressed: () async {
                                  final moved =
                                      await ctrl.moveInvalidCodesToCampaign(
                                    fromCampaign: PromoCampaign.gamingZabka,
                                    toCampaign:
                                        PromoCampaign.sevenDaysGameticon,
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Przeniesiono $moved błędnych kodów z Gamingcards do 7Days.',
                                        ),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.bakery_dining, size: 18),
                                label: Text(
                                  'Błędne Gaming → 7Days ($gamingMovableCount)',
                                ),
                              ),
                            if (sevenDaysMovableCount > 0)
                              FilledButton.tonalIcon(
                                onPressed: () async {
                                  final moved =
                                      await ctrl.moveInvalidCodesToCampaign(
                                    fromCampaign:
                                        PromoCampaign.sevenDaysGameticon,
                                    toCampaign: PromoCampaign.gamingZabka,
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Przeniesiono $moved błędnych kodów z 7Days do Gamingcards.',
                                        ),
                                      ),
                                    );
                                  }
                                },
                                icon:
                                    const Icon(Icons.sports_esports, size: 18),
                                label: Text(
                                  'Błędne 7Days → Gaming ($sevenDaysMovableCount)',
                                ),
                              ),
                            if (exhaustedCount > 0)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: colors.dangerText,
                                  side: BorderSide(
                                    color: colors.dangerText.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                onPressed: () => _confirmDeleteExhausted(
                                  context,
                                  exhaustedCount,
                                ),
                                icon: const Icon(Icons.delete_sweep, size: 18),
                                label: Text(
                                  'Usuń odrzucone ($exhaustedCount)',
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              ],

              // Filter chips with live counts
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: Text(
                      ctrl.promoCodes.isEmpty
                          ? 'Wszystkie kampanie'
                          : 'Wszystkie (${ctrl.promoCodes.length})',
                    ),
                    selected: _campaignFilter == null,
                    onSelected: (_) => setState(() => _campaignFilter = null),
                  ),
                  ChoiceChip(
                    label: Text(
                      (campaignCounts[PromoCampaign.gamingZabka] ?? 0) > 0
                          ? 'Gamingcards (${campaignCounts[PromoCampaign.gamingZabka]})'
                          : 'Gamingcards',
                    ),
                    selected: _campaignFilter == PromoCampaign.gamingZabka,
                    onSelected: (_) => setState(
                      () => _campaignFilter = PromoCampaign.gamingZabka,
                    ),
                  ),
                  ChoiceChip(
                    label: Text(
                      (campaignCounts[PromoCampaign.sevenDaysGameticon] ?? 0) >
                              0
                          ? '7Days (${campaignCounts[PromoCampaign.sevenDaysGameticon]})'
                          : '7Days',
                    ),
                    selected:
                        _campaignFilter == PromoCampaign.sevenDaysGameticon,
                    onSelected: (_) => setState(
                      () => _campaignFilter = PromoCampaign.sevenDaysGameticon,
                    ),
                  ),
                  ChoiceChip(
                    label: Text(
                      (campaignCounts[PromoCampaign.pepsiGrajOSzame] ?? 0) > 0
                          ? 'Pepsi Graj o Szamę (${campaignCounts[PromoCampaign.pepsiGrajOSzame]})'
                          : 'Pepsi Graj o Szamę',
                    ),
                    selected: _campaignFilter == PromoCampaign.pepsiGrajOSzame,
                    onSelected: (_) => setState(
                      () => _campaignFilter = PromoCampaign.pepsiGrajOSzame,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilterChip(
                    label: const Text('Wszystkie statusy'),
                    selected: _statusFilter == null,
                    onSelected: (_) => setState(() => _statusFilter = null),
                  ),
                  for (final status in PromoCodeStatus.values)
                    FilterChip(
                      label: Text(
                        (statusCounts[status] ?? 0) > 0
                            ? '${status.label} (${statusCounts[status]})'
                            : status.label,
                      ),
                      selected: _statusFilter == status,
                      onSelected: (_) => setState(() => _statusFilter = status),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'Brak kodów pasujących do filtrów.',
                      style: TextStyle(color: colors.mutedText),
                    ),
                  ),
                )
              else
                for (final code in filtered) ...[
                  _PromoCodeTile(
                    item: code,
                    onEditPin: () => _showEditPinDialog(context, code),
                    onRetry: () => ctrl.resetPromoCodeToPending(code.id!),
                    onExhaust: () => ctrl.markPromoCodeExhausted(code.id!),
                    onSwitchCampaign: (targetCampaign) async {
                      await ctrl.movePromoCodeToCampaign(
                        code.id!,
                        targetCampaign,
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Przeniesiono ${code.code} do ${targetCampaign.label}.',
                            ),
                          ),
                        );
                      }
                    },
                    onRunSingle: () {
                      if (code.campaign == PromoCampaign.gamingZabka) {
                        _startGamingQueue(context, [code]);
                      } else if (code.campaign ==
                          PromoCampaign.sevenDaysGameticon) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => WebViewQueueScreen.sevenDaysRedeem(
                              controller: ctrl,
                              promoCodes: [code],
                            ),
                          ),
                        );
                      } else if (code.campaign ==
                          PromoCampaign.pepsiGrajOSzame) {
                        _openPepsiQueue(context, ctrl, [code]);
                      }
                    },
                    onCopyCode: () {
                      HapticFeedback.lightImpact();
                      Clipboard.setData(ClipboardData(text: code.code));
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text('Skopiowano kod: ${code.code}'),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                    },
                    onDelete: () => _confirmDeletePromoCode(context, code),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _buildPepsiGrajOSzameCard({
    required BuildContext context,
    required WalletController ctrl,
    required List<PromoCode> pepsiPending,
    required AppColors colors,
  }) {
    final usedToday = ctrl.pepsiSubmissionsToday();
    final remainingToday = ctrl.pepsiRemainingToday();
    final limitReached = usedToday >= WalletController.pepsiDailyLimit;
    final apiStatus = ctrl.pepsiParticipationStatus;
    final isChecking = ctrl.isCheckingPepsiStatus;

    final String statusLabel;
    final Color statusBg;
    final Color statusFg;
    final IconData statusIcon;

    if (apiStatus == null) {
      statusLabel = 'Status promocji nieznany';
      statusBg = colors.monoSurface;
      statusFg = colors.mutedText;
      statusIcon = Icons.help_outline;
    } else if (apiStatus.isOpen == true) {
      statusLabel = 'Promocja aktywna';
      statusBg = colors.successSurface;
      statusFg = colors.successText;
      statusIcon = Icons.check_circle_outline;
    } else if (apiStatus.isOpen == false) {
      statusLabel = 'Promocja zakończona';
      statusBg = colors.dangerSurface;
      statusFg = colors.dangerText;
      statusIcon = Icons.cancel_outlined;
    } else {
      statusLabel = 'Nie udało się sprawdzić';
      statusBg = colors.warningSurface;
      statusFg = colors.warningText;
      statusIcon = Icons.warning_amber_rounded;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.local_pizza,
                  color: Color(0xFF004B93),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Pepsi Graj o Szamę',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
                Text(
                  '${pepsiPending.length} do zgłoszenia',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.mutedText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Otwiera stronę promocji Joy. Uzupełnij kod przyciskiem „Wypełnij”, wyślij ręcznie i zapisz wynik.',
              style: TextStyle(fontSize: 12, color: colors.mutedText),
            ),
            const SizedBox(height: 10),
            // Daily limit progress (max 10 submissions/day)
            Row(
              children: [
                Icon(
                  limitReached
                      ? Icons.error_outline
                      : Icons.today_outlined,
                  size: 16,
                  color: limitReached ? colors.dangerText : colors.mutedText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    limitReached
                        ? 'Dzisiaj: $usedToday / ${WalletController.pepsiDailyLimit} (limit dzienny osiągnięty)'
                        : 'Dzisiaj: $usedToday / ${WalletController.pepsiDailyLimit} (zostało $remainingToday)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: limitReached
                          ? colors.dangerText
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (usedToday / WalletController.pepsiDailyLimit)
                    .clamp(0.0, 1.0),
                minHeight: 6,
                color: limitReached
                    ? colors.dangerText
                    : const Color(0xFF004B93),
                backgroundColor: colors.monoSurface,
              ),
            ),
            const SizedBox(height: 10),
            // Public Joy API participation status check (node/3041)
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(statusIcon, size: 15, color: statusFg),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: statusFg,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: isChecking
                      ? null
                      : () => ctrl.checkPepsiParticipationStatus(),
                  icon: isChecking
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync, size: 16),
                  label: const Text(
                    'Sprawdź',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Physical pull-tabs retention reminder (until 30.12.2026)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: colors.warningSurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 16,
                    color: colors.warningText,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Zachowaj zawleczki do 30.12.2026 — organizator może poprosić o ich wysłanie.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.warningText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: pepsiPending.isEmpty
                  ? null
                  : () => _openPepsiQueue(context, ctrl, pepsiPending),
              icon: const Icon(Icons.open_in_browser),
              label: Text(
                'Odbierz bony Pepsi (${pepsiPending.length})',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPepsiQueue(
    BuildContext context,
    WalletController ctrl,
    List<PromoCode> codes,
  ) async {
    final usedToday = ctrl.pepsiSubmissionsToday();
    if (usedToday >= WalletController.pepsiDailyLimit) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Dzienny limit 10 zgłoszeń'),
          content: Text(
            'Zgłoszono już dzisiaj $usedToday z ${WalletController.pepsiDailyLimit} kodów.\n\nOtworzyć kolejkę mimo to?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Wrócę jutro'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Otwórz mimo to'),
            ),
          ],
        ),
      );
      if (proceed != true || !context.mounted) return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebViewQueueScreen.pepsiGrajOSzameRedeem(
          controller: ctrl,
          promoCodes: codes,
        ),
      ),
    );
  }

  Future<void> _startGamingQueue(
    BuildContext context,
    List<PromoCode> codes,
  ) async {
    final defaultPin = widget.controller.settings.defaultAccessPin;
    final missingPin = codes.any(
      (c) => (c.accessPin == null || c.accessPin!.isEmpty) && defaultPin.isEmpty,
    );

    if (missingPin) {
      final entered = await showDialog<String>(
        context: context,
        builder: (_) => const _PromoPinDialog(
          title: 'Ustaw 6-cyfrowy PIN dostępu',
          description:
              'Strona gaming.zabka.pl wymaga 6-cyfrowego PIN-u dostępu. Zapiszemy go w Ustawieniach.',
          initialPin: '',
          confirmLabel: 'Zapisz i uruchom',
        ),
      );
      if (entered == null) return;
      await widget.controller.setDefaultAccessPin(entered);
    }

    await widget.controller.runGamingcardsQueue(specificCodes: codes);
  }

  Future<void> _showEditPinDialog(BuildContext context, PromoCode code) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _PromoPinDialog(
        title: 'PIN dostępu: ${code.code}',
        initialPin: code.accessPin ?? '',
        confirmLabel: 'Zapisz',
      ),
    );
    if (updated != null && RegExp(r'^[0-9]{6}$').hasMatch(updated)) {
      await widget.controller.updatePromoCodePin(code.id!, updated);
    }
  }
}

class _PromoPinDialog extends StatefulWidget {
  const _PromoPinDialog({
    required this.title,
    this.description,
    required this.initialPin,
    required this.confirmLabel,
  });

  final String title;
  final String? description;
  final String initialPin;
  final String confirmLabel;

  @override
  State<_PromoPinDialog> createState() => _PromoPinDialogState();
}

class _PromoPinDialogState extends State<_PromoPinDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialPin);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _ctrl.text.trim();
    if (RegExp(r'^[0-9]{6}$').hasMatch(val)) {
      Navigator.of(context).pop(val);
    } else {
      setState(() => _error = 'Wpisz dokładnie 6 cyfr.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.description != null) ...[
            Text(widget.description!),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '6-cyfrowy PIN',
              hintText: 'np. 123456',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _PromoCodeTile extends StatelessWidget {
  const _PromoCodeTile({
    required this.item,
    required this.onCopyCode,
    required this.onEditPin,
    required this.onRetry,
    required this.onExhaust,
    required this.onSwitchCampaign,
    required this.onRunSingle,
    required this.onDelete,
  });

  final PromoCode item;
  final VoidCallback onCopyCode;
  final VoidCallback onEditPin;
  final VoidCallback onRetry;
  final VoidCallback onExhaust;
  final ValueChanged<PromoCampaign> onSwitchCampaign;
  final VoidCallback onRunSingle;
  final VoidCallback onDelete;

  Color _statusColor(BuildContext context, PromoCodeStatus status) {
    final colors = AppColors.of(context);
    return switch (status) {
      PromoCodeStatus.pending =>
        colors.isDark ? Colors.lightBlue.shade300 : Colors.blue.shade700,
      PromoCodeStatus.redeemed => colors.accentText,
      PromoCodeStatus.noWin => colors.mutedText,
      PromoCodeStatus.invalid => colors.dangerText,
      PromoCodeStatus.taken => colors.warningText,
      PromoCodeStatus.error => colors.dangerText,
      PromoCodeStatus.exhausted => colors.mutedText,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = _statusColor(context, item.status);
    return Card(
      child: ListTile(
        onTap: onCopyCode,
        title: Row(
          children: [
            Expanded(
              child: Text(
                item.code,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                item.status.label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            Text(
              [
                item.campaign.label,
                if (item.accessPin != null && item.accessPin!.isNotEmpty)
                  'PIN dostępu: ${item.accessPin}',
              ].join(' • '),
              style: const TextStyle(fontSize: 12),
            ),
            if (item.lastError != null && item.lastError!.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                item.lastError!,
                style: TextStyle(
                  fontSize: 12,
                  color: item.status == PromoCodeStatus.noWin
                      ? colors.mutedText
                      : colors.dangerText,
                ),
              ),
            ],
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) {
            if (action == 'run') onRunSingle();
            if (action == 'pin') onEditPin();
            if (action == 'retry') onRetry();
            if (action == 'exhaust') onExhaust();
            if (action == 'move_7days') {
              onSwitchCampaign(PromoCampaign.sevenDaysGameticon);
            }
            if (action == 'move_gaming') {
              onSwitchCampaign(PromoCampaign.gamingZabka);
            }
            if (action == 'delete') onDelete();
          },
          itemBuilder: (_) => [
            if (item.status != PromoCodeStatus.redeemed &&
                item.status != PromoCodeStatus.noWin &&
                !item.isExhausted)
              const PopupMenuItem(
                value: 'run',
                child: Text('Aktywuj / wymień teraz'),
              ),
            if (item.canMoveTo(PromoCampaign.sevenDaysGameticon))
              const PopupMenuItem(
                value: 'move_7days',
                child: Text('Przenieś do 7Days (Gameticon)'),
              ),
            if (item.canMoveTo(PromoCampaign.gamingZabka))
              const PopupMenuItem(
                value: 'move_gaming',
                child: Text('Przenieś do Gamingcards'),
              ),
            if (item.campaign == PromoCampaign.gamingZabka &&
                !item.isExhausted)
              const PopupMenuItem(
                value: 'pin',
                child: Text('Ustaw / zmień PIN dostępu'),
              ),
            if (item.status != PromoCodeStatus.pending &&
                item.status != PromoCodeStatus.redeemed &&
                !item.isExhausted)
              const PopupMenuItem(
                value: 'retry',
                child: Text('Przywróć do kolejki'),
              ),
            if (item.status != PromoCodeStatus.redeemed &&
                item.status != PromoCodeStatus.noWin &&
                !item.isExhausted)
              const PopupMenuItem(
                value: 'exhaust',
                child: Text('Odrzuć kod'),
              ),
            const PopupMenuItem(
              value: 'delete',
              child: Text('Usuń kod', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      ),
    );
  }
}
