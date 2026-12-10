import 'package:flutter/material.dart';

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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final gamingPending = ctrl.pendingCodesFor(PromoCampaign.gamingZabka);
        final sevenDaysPending =
            ctrl.pendingCodesFor(PromoCampaign.sevenDaysGameticon);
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

        final filtered = ctrl.promoCodes.where((code) {
          if (_campaignFilter != null && code.campaign != _campaignFilter) {
            return false;
          }
          if (_statusFilter != null && code.status != _statusFilter) {
            return false;
          }
          return true;
        }).toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('Kody promocyjne'),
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
              // Action cards for both campaign queues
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
                              'Gamingcards (automatyczne HTTP)',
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
                            ? 'Domyślny 6-cyfrowy PIN dostępu: ${ctrl.settings.defaultAccessPin} (zapisywany przed wysłaniem; działa też dla kodów aktywowanych wcześniej poza aplikacją).'
                            : 'Uwaga: ustaw domyślny 6-cyfrowy PIN dostępu w Ustawieniach (lub przy kodzie) przed pierwszą aktywacją.',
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
                              '7Days Gameticon (kolejka WebView)',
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
                        'Otwiera gameticon.com/mondelez/ w widocznym WebView, wpisuje kod + zgodę i natychmiast zapisuje jednorazową odpowiedź z kartą i PIN-em.',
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
                                'Przenieś TYLKO błędne kody (sprawdzone w obu promocjach są automatycznie odrzucane):',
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
                                  foregroundColor: Colors.red.shade800,
                                  side: BorderSide(color: Colors.red.shade300),
                                ),
                                onPressed: () async {
                                  final removed =
                                      await ctrl.deleteAllExhaustedPromoCodes();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Usunięto $removed odrzuconych kodów.',
                                        ),
                                      ),
                                    );
                                  }
                                },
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

              // Filter chips
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Wszystkie kampanie'),
                    selected: _campaignFilter == null,
                    onSelected: (_) => setState(() => _campaignFilter = null),
                  ),
                  ChoiceChip(
                    label: const Text('Gamingcards'),
                    selected: _campaignFilter == PromoCampaign.gamingZabka,
                    onSelected: (_) => setState(
                      () => _campaignFilter = PromoCampaign.gamingZabka,
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('7Days'),
                    selected:
                        _campaignFilter == PromoCampaign.sevenDaysGameticon,
                    onSelected: (_) => setState(
                      () => _campaignFilter = PromoCampaign.sevenDaysGameticon,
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
                      label: Text(status.label),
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
                      }
                    },
                    onDelete: () => ctrl.deletePromoCode(code.id!),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        );
      },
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
          title: 'Ustaw domyślny 6-cyfrowy PIN',
          description:
              'gaming.zabka.pl wymaga 6-cyfrowego PIN-u dostępu przy pierwszej aktywacji. Zapiszemy go w Ustawieniach i przy każdym kodzie przed wysłaniem.',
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
              labelText: '6-cyfrowy access_pin',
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
    required this.onEditPin,
    required this.onRetry,
    required this.onExhaust,
    required this.onSwitchCampaign,
    required this.onRunSingle,
    required this.onDelete,
  });

  final PromoCode item;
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
                style: TextStyle(fontSize: 12, color: colors.dangerText),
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
            if (item.status != PromoCodeStatus.redeemed && !item.isExhausted)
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
            if (item.status != PromoCodeStatus.redeemed && !item.isExhausted)
              const PopupMenuItem(
                value: 'exhaust',
                child: Text('Odrzuć (wyklucz z kolejek)'),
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
