import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
import '../../models/promo_code.dart';
import '../../services/webview_scripts.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';

enum WebViewQueueKind { balanceRefresh, sevenDaysRedeem }

class WebViewQueueScreen extends StatefulWidget {
  const WebViewQueueScreen._({
    required this.controller,
    required this.kind,
    this.cards = const [],
    this.promoCodes = const [],
  });

  factory WebViewQueueScreen.balanceRefresh({
    required WalletController controller,
    required List<GiftCard> cards,
  }) {
    return WebViewQueueScreen._(
      controller: controller,
      kind: WebViewQueueKind.balanceRefresh,
      cards: cards,
    );
  }

  factory WebViewQueueScreen.sevenDaysRedeem({
    required WalletController controller,
    required List<PromoCode> promoCodes,
  }) {
    return WebViewQueueScreen._(
      controller: controller,
      kind: WebViewQueueKind.sevenDaysRedeem,
      promoCodes: promoCodes,
    );
  }

  final WalletController controller;
  final WebViewQueueKind kind;
  final List<GiftCard> cards;
  final List<PromoCode> promoCodes;

  @override
  State<WebViewQueueScreen> createState() => _WebViewQueueScreenState();
}

class _WebViewQueueScreenState extends State<WebViewQueueScreen> {
  static const String _viewType = 'dev.ketr4x.zielony_portfel/safe_webview';

  MethodChannel? _webChannel;
  int _index = 0;
  int _savedCount = 0;
  bool _isLoadingPage = true;
  bool _finished = false;
  bool _isHandlingResult = false;
  String? _statusBanner;
  bool _statusIsError = false;

  int get _total => widget.kind == WebViewQueueKind.balanceRefresh
      ? widget.cards.length
      : widget.promoCodes.length;

  String get _targetUrl => widget.kind == WebViewQueueKind.balanceRefresh
      ? WebViewScripts.zabkaBalanceUrl
      : WebViewScripts.gameticonMondelezUrl;

  String get _hookScript => widget.kind == WebViewQueueKind.balanceRefresh
      ? WebViewScripts.zabkaBalanceHookJs
      : WebViewScripts.gameticonRedeemHookJs;

  GiftCard? get _currentCard =>
      widget.kind == WebViewQueueKind.balanceRefresh &&
              _index < widget.cards.length
          ? widget.cards[_index]
          : null;

  PromoCode? get _currentPromo =>
      widget.kind == WebViewQueueKind.sevenDaysRedeem &&
              _index < widget.promoCodes.length
          ? widget.promoCodes[_index]
          : null;

  @override
  void dispose() {
    _webChannel?.setMethodCallHandler(null);
    _webChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final channel =
        MethodChannel('dev.ketr4x.zielony_portfel/safe_webview_$viewId');
    _webChannel = channel;
    channel.setMethodCallHandler(_handleNativeCallback);
  }

  Future<dynamic> _handleNativeCallback(MethodCall call) async {
    if (!mounted) return null;
    switch (call.method) {
      case 'onPageStarted':
        setState(() => _isLoadingPage = true);
        break;
      case 'onPageFinished':
        final finishedUrl = (call.arguments?.toString() ?? '').toLowerCase();
        setState(() => _isLoadingPage = false);
        final isTargetHost = widget.kind == WebViewQueueKind.balanceRefresh
            ? finishedUrl.contains('zabka.pl')
            : finishedUrl.contains('gameticon.com');
        if (!isTargetHost) break;
        await Future<void>.delayed(const Duration(milliseconds: 550));
        if (mounted && !_finished) {
          await _fillCurrentForm();
        }
        break;
      case 'onBridgeMessage':
        final raw = call.arguments;
        if (raw is String) {
          try {
            final decoded = jsonDecode(raw);
            await _handleBridgePayload(decoded);
          } catch (_) {}
        }
        break;
      case 'onRendererRecovered':
        setState(() {
          _isLoadingPage = true;
          _statusIsError = false;
          _statusBanner =
              'WebView odzyskał stabilność po błędzie Chromium — przeładowuję bieżącą pozycję...';
        });
        break;
      case 'onMainFrameError':
        final msg = call.arguments?.toString() ?? 'Błąd ładowania strony.';
        setState(() {
          _isLoadingPage = false;
          _statusIsError = true;
          _statusBanner = 'Błąd strony: $msg (kliknij odśwież na górze)';
        });
        break;
    }
    return null;
  }

  Future<void> _runJs(String script) async {
    final ch = _webChannel;
    if (ch == null || !mounted) return;
    try {
      await ch.invokeMethod<void>('runJavaScript', {'script': script});
    } catch (_) {}
  }

  Future<void> _loadTargetUrl() async {
    final ch = _webChannel;
    if (ch == null || !mounted) return;
    try {
      await ch.invokeMethod<void>('loadUrl', {'url': _targetUrl});
    } catch (_) {}
  }

  Future<void> _reloadPage() async {
    final ch = _webChannel;
    if (ch == null || !mounted) return;
    setState(() => _isLoadingPage = true);
    try {
      await ch.invokeMethod<void>('reload');
    } catch (_) {}
  }

  Future<void> _fillCurrentForm() async {
    if (_finished || !mounted) return;
    await _runJs(_hookScript);

    if (widget.kind == WebViewQueueKind.balanceRefresh) {
      final card = _currentCard;
      if (card == null) return;
      await _runJs(
        WebViewScripts.buildZabkaFillJs(
          cardNumber: card.cardNumber,
          pin: card.pin,
        ),
      );
    } else {
      final promo = _currentPromo;
      if (promo == null) return;
      await _runJs(
        WebViewScripts.buildGameticonFillJs(code: promo.code),
      );
    }
  }

  Future<void> _advanceToNext({bool reloadPage = true}) async {
    if (_index + 1 >= _total) {
      if (!mounted) return;
      setState(() => _finished = true);
      return;
    }

    setState(() {
      _index++;
    });

    if (reloadPage) {
      await _loadTargetUrl();
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _fillCurrentForm();
    }
  }

  Future<void> _handleBridgePayload(dynamic rawArg) async {
    if (_isHandlingResult || rawArg is! Map) return;
    final payload = Map<String, dynamic>.from(rawArg);
    final type = payload['type'] as String? ?? '';

    if (type == 'zabka_balance_response' &&
        widget.kind == WebViewQueueKind.balanceRefresh) {
      await _handleZabkaBalanceResponse(payload);
    } else if (type == 'gameticon_redeem_response' &&
        widget.kind == WebViewQueueKind.sevenDaysRedeem) {
      await _handleGameticonRedeemResponse(payload);
    }
  }

  Future<void> _handleZabkaBalanceResponse(Map<String, dynamic> payload) async {
    _isHandlingResult = true;
    try {
      final status = (payload['status'] as num?)?.toInt() ?? 0;
      final cardNumber = (payload['cardNumber'] as String? ??
              _currentCard?.cardNumber ??
              '')
          .trim();
      final data = payload['data'] is Map
          ? Map<String, dynamic>.from(payload['data'] as Map)
          : <String, dynamic>{};

      if (status == 403) {
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusBanner =
              'HTTP 403 — limit zapytań na zabka.pl. Odczekaj chwilę przed kolejną kartą.';
        });
        return;
      }

      final message = data['message'] as String?;
      if (message != null && message.isNotEmpty && data['details'] == null) {
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusBanner = 'Odpowiedź zabka.pl: $message';
        });
        return;
      }

      if (status >= 200 && status < 300 && data['details'] != null) {
        final parsed = await widget.controller.applyZabkaBalancePayload(
          cardNumber: cardNumber,
          payload: data,
        );
        final profileLabel =
            ZabkaCardProfiles.labelFor(parsed.profileId, null);
        final balText = parsed.balanceGrosze != null
            ? AppFormatters.grosze(parsed.balanceGrosze!)
            : 'zaktualizowano';

        if (!mounted) return;
        setState(() {
          _savedCount++;
          _statusIsError = false;
          _statusBanner =
              'Zapisano saldo: $balText ($profileLabel, ${parsed.events.length} operacji).';
        });

        await Future<void>.delayed(const Duration(milliseconds: 800));
        if (mounted) {
          await _advanceToNext(reloadPage: true);
        }
      }
    } finally {
      _isHandlingResult = false;
    }
  }

  Future<void> _handleGameticonRedeemResponse(
    Map<String, dynamic> payload,
  ) async {
    _isHandlingResult = true;
    try {
      final status = (payload['status'] as num?)?.toInt() ?? 0;
      final submittedCode =
          (payload['code'] as String?) ?? _currentPromo?.code;
      final data = payload['data'] is Map
          ? Map<String, dynamic>.from(payload['data'] as Map)
          : <String, dynamic>{};

      if (status == 200 && data['ok'] == true && data['card'] is Map) {
        final cardJson = Map<String, dynamic>.from(data['card'] as Map);
        final saved = await widget.controller.saveGameticonRedeemedCard(
          promoCodeId: _currentPromo?.id,
          promoCodeText: submittedCode,
          cardJson: cardJson,
        );

        if (!mounted) return;
        setState(() {
          _savedCount++;
          _statusIsError = false;
          _statusBanner =
              'ZAPISANO KARTĘ 7DAYS: ${saved.formattedCardNumber} | PIN: ${saved.pin}';
        });

        await Future<void>.delayed(const Duration(milliseconds: 1100));
        if (mounted) {
          await _advanceToNext(reloadPage: true);
        }
        return;
      }

      final errorCode = (data['error'] as String? ?? '').toUpperCase();
      final message = (data['message'] as String?) ??
          'Błąd wymiany kodu (HTTP $status${errorCode.isNotEmpty ? ', $errorCode' : ''}).';

      if (status == 403 || errorCode == 'TURNSTILE_FAILED') {
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusBanner =
              'Weryfikacja Turnstile nie powiodła się — potwierdź ją ponownie.';
        });
        return;
      }

      if (status == 429) {
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusBanner =
              'Zbyt wiele prób (HTTP 429) — odczekaj chwilę przed kolejnym kodem.';
        });
        return;
      }

      if (_currentPromo?.id != null &&
          (status == 400 || status == 404 || status == 422)) {
        final becameExhausted = await widget.controller.recordPromoCodeFailure(
          promoCodeId: _currentPromo!.id!,
          campaign: PromoCampaign.sevenDaysGameticon,
          status:
              status == 404 ? PromoCodeStatus.invalid : PromoCodeStatus.error,
          message: message,
          markCampaignFailed: status == 400 || status == 404,
        );
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusBanner = becameExhausted
              ? 'Kod odrzucony (nie działa w żadnej promocji) — pominięto i wykluczono z kolejek.'
              : message;
        });
        if (becameExhausted) {
          await Future<void>.delayed(const Duration(milliseconds: 1100));
          if (mounted) await _advanceToNext(reloadPage: true);
        }
        return;
      }

      if (!mounted) return;
      setState(() {
        _statusIsError = true;
        _statusBanner = message;
      });
    } finally {
      _isHandlingResult = false;
    }
  }

  Widget _buildNativeWebView() {
    final creationParams = <String, dynamic>{
      'initialUrl': _targetUrl,
      'hookScript': _hookScript,
    };

    // Use true Hybrid Composition (`initExpensiveAndroidView`) so Chromium WebView
    // renders smoothly on Vulkan/Impeller and foldable screens without TextureLayer crashes.
    return PlatformViewLink(
      viewType: _viewType,
      surfaceFactory: (context, controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        );
      },
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: _viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: creationParams,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () {
            params.onFocusChanged(true);
          },
        )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..addOnPlatformViewCreatedListener(_onPlatformViewCreated)
          ..create();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.kind == WebViewQueueKind.balanceRefresh
        ? 'Odświeżanie sald (zabka.pl)'
        : 'Wymiana kodów 7Days';

    if (_total == 0) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: Text('Kolejka jest pusta.')),
      );
    }

    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (!_finished)
            IconButton(
              tooltip: 'Odśwież stronę',
              icon: const Icon(Icons.refresh),
              onPressed: _reloadPage,
            ),
          if (!_finished)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).appBarTheme.foregroundColor,
              ),
              onPressed: () => _advanceToNext(reloadPage: false),
              icon: const Icon(Icons.skip_next, size: 18),
              label: const Text('Pomiń'),
            ),
        ],
      ),
      body: Column(
        children: [
          // Queue HUD
          Material(
            color: colors.hudSurface,
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _finished
                              ? 'Zakończono'
                              : '${_index + 1} / $_total',
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _finished
                              ? 'Zapisano $_savedCount z $_total pozycji.'
                              : (widget.kind == WebViewQueueKind.balanceRefresh
                                  ? 'Karta: ${_currentCard!.formattedCardNumber}  •  PIN: ${_currentCard!.pin}'
                                  : 'Kod: ${_currentPromo!.code}'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (!_finished)
                        TextButton(
                          onPressed: _fillCurrentForm,
                          child: const Text('Wypełnij'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _finished
                        ? 'Wszystkie zapisane dane trafiły od razu do bazy i kopii zapasowej.'
                        : 'Pola są wpisywane automatycznie. Zatwierdź Cloudflare Turnstile i kliknij przycisk na stronie — wynik zapisze się sam.',
                    style: TextStyle(fontSize: 12, color: colors.mutedText),
                  ),
                  if (_statusBanner != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _statusIsError
                            ? colors.dangerSurface
                            : colors.successSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _statusIsError
                              ? colors.dangerText.withValues(alpha: 0.45)
                              : colors.successText.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        _statusBanner!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _statusIsError
                              ? colors.dangerText
                              : colors.successText,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          if (_isLoadingPage && !_finished)
            const LinearProgressIndicator(minHeight: 3),

          Expanded(
            child: _finished
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.check_circle,
                            size: 72,
                            color: Color(0xFF00A859),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Kolejka zakończona!',
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Zapisano $_savedCount z $_total pozycji w lokalnej bazie SQLite.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Wróć do portfela'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _buildNativeWebView(),
          ),
        ],
      ),
    );
  }
}
