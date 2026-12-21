import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../data/promo_product_catalog.dart';
import '../../models/card_profile.dart';
import '../../models/gift_card.dart';
import '../../models/promo_code.dart';
import '../../services/voucher_text_parser.dart';
import '../../services/webview_scripts.dart';
import '../../services/zabka_html_parser.dart';
import '../../state/wallet_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/formatters.dart';

enum WebViewQueueKind { balanceRefresh, sevenDaysRedeem, pepsiGrajOSzameRedeem }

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

  factory WebViewQueueScreen.pepsiGrajOSzameRedeem({
    required WalletController controller,
    required List<PromoCode> promoCodes,
  }) {
    return WebViewQueueScreen._(
      controller: controller,
      kind: WebViewQueueKind.pepsiGrajOSzameRedeem,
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
  bool _pepsiOnLoginPage = false;
  int _pepsiWonCount = 0;

  int get _total => widget.kind == WebViewQueueKind.balanceRefresh
      ? widget.cards.length
      : widget.promoCodes.length;

  String get _targetUrl => switch (widget.kind) {
        WebViewQueueKind.balanceRefresh => WebViewScripts.zabkaBalanceUrl,
        WebViewQueueKind.sevenDaysRedeem => WebViewScripts.gameticonMondelezUrl,
        WebViewQueueKind.pepsiGrajOSzameRedeem =>
          WebViewScripts.pepsiGrajOSzameUrl,
      };

  // Pepsi runs with NO JS hooks / NO fetch or XHR monkey-patching to stay safe
  // with F5 Bot Defense / Imperva WAF and lottery rules (pkt 18).
  String get _hookScript => switch (widget.kind) {
        WebViewQueueKind.balanceRefresh => WebViewScripts.zabkaBalanceHookJs,
        WebViewQueueKind.sevenDaysRedeem =>
          WebViewScripts.gameticonRedeemHookJs,
        WebViewQueueKind.pepsiGrajOSzameRedeem => '',
      };

  GiftCard? get _currentCard =>
      widget.kind == WebViewQueueKind.balanceRefresh &&
              _index < widget.cards.length
          ? widget.cards[_index]
          : null;

  PromoCode? get _currentPromo =>
      widget.kind != WebViewQueueKind.balanceRefresh &&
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
        if (widget.kind == WebViewQueueKind.pepsiGrajOSzameRedeem) {
          final isAuth = finishedUrl.contains('/login') ||
              finishedUrl.contains('/register') ||
              finishedUrl.contains('auth.joy-pepsico') ||
              finishedUrl.contains('okta');
          setState(() {
            _pepsiOnLoginPage = isAuth;
            if (isAuth) {
              _statusIsError = false;
              _statusBanner =
                  'Zaloguj się na konto Joy. Po przejściu do formularza kliknij „Wypełnij”.';
            }
          });
          // Do NOT inject JS automatically on joy-pepsico.eu — only when the
          // user explicitly taps "Wypełnij".
          break;
        }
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
          _statusBanner = 'Odświeżam stronę po chwilowym błędzie...';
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
    if (_hookScript.isNotEmpty) {
      await _runJs(_hookScript);
    }

    if (widget.kind == WebViewQueueKind.balanceRefresh) {
      final card = _currentCard;
      if (card == null) return;
      await _runJs(
        WebViewScripts.buildZabkaFillJs(
          cardNumber: card.cardNumber,
          pin: card.pin,
        ),
      );
    } else if (widget.kind == WebViewQueueKind.sevenDaysRedeem) {
      final promo = _currentPromo;
      if (promo == null) return;
      await _runJs(
        WebViewScripts.buildGameticonFillJs(code: promo.code),
      );
    } else if (widget.kind == WebViewQueueKind.pepsiGrajOSzameRedeem) {
      final promo = _currentPromo;
      if (promo == null) return;
      if (_pepsiOnLoginPage) {
        if (mounted) {
          setState(() {
            _statusIsError = false;
            _statusBanner =
                'Najpierw zaloguj się na konto Joy, potem kliknij „Wypełnij”.';
          });
        }
        return;
      }
      await _runJs(
        WebViewScripts.buildPepsiGrajOSzameFillJs(code: promo.code),
      );
      if (mounted) {
        setState(() {
          _statusIsError = false;
          _statusBanner =
              'Wpisano ${promo.code}. Wyślij formularz na stronie i zapisz wynik powyżej.';
        });
      }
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
    } else if (widget.kind != WebViewQueueKind.pepsiGrajOSzameRedeem) {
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
              'Za dużo zapytań do zabka.pl. Odczekaj chwilę i spróbuj ponownie.';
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
              'Zapisano kartę 7Days: ${saved.formattedCardNumber} • PIN: ${saved.pin}';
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
          _statusBanner = 'Weryfikacja nie powiodła się — spróbuj ponownie.';
        });
        return;
      }

      if (status == 429) {
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusBanner = 'Zbyt wiele prób — odczekaj chwilę przed kolejnym kodem.';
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
              ? 'Kod nie działa w żadnej promocji — pominięto.'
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

  Future<void> _copyCurrentPepsiCode() async {
    final promo = _currentPromo;
    if (promo == null || _finished) return;
    await Clipboard.setData(ClipboardData(text: promo.code));
    if (!mounted) return;
    setState(() {
      _statusIsError = false;
      _statusBanner = 'Skopiowano ${promo.code} do schowka.';
    });
  }

  Future<void> _markCurrentPepsiFailureManual(PromoCodeStatus status) async {
    final promo = _currentPromo;
    if (promo == null || _finished) return;
    if (promo.id != null) {
      await widget.controller.recordPromoCodeFailure(
        promoCodeId: promo.id!,
        campaign: PromoCampaign.pepsiGrajOSzame,
        status: status,
        message: status == PromoCodeStatus.taken
            ? 'Kod już użyty.'
            : 'Nieprawidłowy kod.',
        markCampaignFailed: false,
      );
    }
    if (!mounted) return;
    setState(() {
      _statusIsError = true;
      _statusBanner = status == PromoCodeStatus.taken
          ? '${promo.code} oznaczony jako użyty.'
          : '${promo.code} oznaczony jako błędny.';
    });
    await _advanceToNext(reloadPage: true);
  }

  Future<void> _markCurrentPepsiNoWinManual() async {
    final promo = _currentPromo;
    if (promo == null || _finished) return;
    if (promo.id != null) {
      await widget.controller.recordPromoCodeNoWin(
        promoCodeId: promo.id!,
        message: 'Brak wygranej.',
      );
    }
    if (!mounted) return;
    setState(() {
      _savedCount++;
      _statusIsError = false;
      _statusBanner = '${promo.code} — brak wygranej.';
    });
    await _advanceToNext(reloadPage: true);
  }

  Future<void> _showManualCaptureVoucherDialog({
    int? defaultValueGrosze,
    String? defaultExpiresRaw,
  }) async {
    final promo = _currentPromo;
    final codeCtrl = TextEditingController();
    final valueCtrl = TextEditingController(
      text: ((defaultValueGrosze ?? 1000) / 100)
          .toStringAsFixed(2)
          .replaceAll('.', ','),
    );
    final expiryCtrl = TextEditingController(
      text: defaultExpiresRaw ??
          PromoCatalogId.pepsiGrajOSzame.defaultExpiryRaw ??
          '30.09.2027',
    );
    String? codeError;
    var saving = false;

    final savedResult = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Zapisz wygrany bon'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Wpisz kod bonu z ekranu albo wklej go ze schowka.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final clip = await Clipboard.getData(Clipboard.kTextPlain);
                      final raw = clip?.text?.trim() ?? '';
                      if (raw.isEmpty) return;
                      final parsed = VoucherTextParser.parse(raw);
                      if (parsed.codes.isNotEmpty) {
                        codeCtrl.text = parsed.codes.first;
                      } else {
                        final cleaned = GiftCard.normalizeIdentifier(
                          raw,
                          CardKind.voucher,
                        );
                        if (cleaned.length >= 4 && cleaned.length <= 24) {
                          codeCtrl.text = cleaned;
                        }
                      }
                      if (parsed.valueGrosze != null) {
                        valueCtrl.text = (parsed.valueGrosze! / 100)
                            .toStringAsFixed(2)
                            .replaceAll('.', ',');
                      }
                      if (parsed.expiresAt != null) {
                        expiryCtrl.text = AppFormatters.date(parsed.expiresAt);
                      }
                      if (codeError != null) {
                        setDialogState(() => codeError = null);
                      }
                    },
                    icon: const Icon(Icons.content_paste, size: 16),
                    label: const Text('Wklej ze schowka'),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: codeCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) {
                    if (codeError != null) {
                      setDialogState(() => codeError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Kod bonu *',
                    hintText: 'np. 640IIC57',
                    errorText: codeError,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: valueCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Wartość',
                          suffixText: 'zł',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: expiryCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ważny do',
                          hintText: '30.09.2027',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
              child: const Text('Anuluj'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final cleaned = GiftCard.normalizeIdentifier(
                        codeCtrl.text,
                        CardKind.voucher,
                      );
                      if (cleaned.length < 4) {
                        setDialogState(
                          () => codeError = 'Wpisz kod bonu (min. 4 znaki).',
                        );
                        return;
                      }
                      setDialogState(() => saving = true);
                      await widget.controller.savePepsiRedeemedVoucher(
                        promoCodeId: promo?.id,
                        promoCodeText: promo?.code,
                        voucherCode: cleaned,
                        valueGrosze:
                            ZabkaHtmlParser.parseAmountToGrosze(
                              valueCtrl.text,
                            ) ??
                                1000,
                        expiresAtRaw: expiryCtrl.text.trim(),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    },
              child: Text(saving ? 'Zapisywanie...' : 'Zapisz i dalej'),
            ),
          ],
        ),
      ),
    );

    codeCtrl.dispose();
    valueCtrl.dispose();
    expiryCtrl.dispose();

    if (savedResult == true && mounted) {
      setState(() {
        _savedCount++;
        _pepsiWonCount++;
        _statusIsError = false;
        _statusBanner = 'Zapisano bon Żabka w portfelu!';
      });
      await _advanceToNext(reloadPage: true);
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
    final title = switch (widget.kind) {
      WebViewQueueKind.balanceRefresh => 'Odświeżanie sald',
      WebViewQueueKind.sevenDaysRedeem => 'Wymiana kodów 7Days',
      WebViewQueueKind.pepsiGrajOSzameRedeem => 'Pepsi Graj o Szamę',
    };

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
                        ? (widget.kind == WebViewQueueKind.pepsiGrajOSzameRedeem
                            ? 'Gotowe — wygrane bony: $_pepsiWonCount.'
                            : 'Wszystkie wyniki zostały zapisane.')
                        : (widget.kind == WebViewQueueKind.pepsiGrajOSzameRedeem
                            ? (_pepsiOnLoginPage
                                ? 'Zaloguj się na konto Joy, potem kliknij „Wypełnij” lub „Kopiuj kod”.'
                                : 'Kliknij „Wypełnij”, wyślij kod na stronie i zapisz wynik powyżej.')
                            : 'Dane wpisują się same. Potwierdź weryfikację i kliknij przycisk na stronie.'),
                    style: TextStyle(fontSize: 12, color: colors.mutedText),
                  ),
                  if (widget.kind == WebViewQueueKind.pepsiGrajOSzameRedeem &&
                      !_finished) ...[
                    const SizedBox(height: 6),
                    ListenableBuilder(
                      listenable: widget.controller,
                      builder: (context, _) {
                        final usedToday =
                            widget.controller.pepsiSubmissionsToday();
                        final limitReached =
                            usedToday >= WalletController.pepsiDailyLimit;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: limitReached
                                        ? colors.dangerSurface
                                        : colors.monoSurface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: limitReached
                                          ? colors.dangerText
                                              .withValues(alpha: 0.5)
                                          : scheme.outlineVariant,
                                    ),
                                  ),
                                  child: Text(
                                    'Dzisiaj: $usedToday / ${WalletController.pepsiDailyLimit}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: limitReached
                                          ? colors.dangerText
                                          : scheme.onSurface,
                                    ),
                                  ),
                                ),
                                ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(Icons.copy, size: 15),
                                  label: const Text(
                                    'Kopiuj kod',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                  onPressed: _copyCurrentPepsiCode,
                                ),
                                ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar:
                                      const Icon(Icons.local_offer, size: 15),
                                  label: const Text(
                                    'Zapisz bon',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                  onPressed: () =>
                                      _showManualCaptureVoucherDialog(),
                                ),
                                ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(Icons.close, size: 15),
                                  label: const Text(
                                    'Brak wygranej',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                  onPressed: _markCurrentPepsiNoWinManual,
                                ),
                                PopupMenuButton<PromoCodeStatus>(
                                  tooltip: 'Oznacz kod jako zajęty lub błędny',
                                  onSelected: _markCurrentPepsiFailureManual,
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: PromoCodeStatus.taken,
                                      child: Text('Oznacz jako już użyty'),
                                    ),
                                    PopupMenuItem(
                                      value: PromoCodeStatus.invalid,
                                      child: Text('Oznacz jako błędny'),
                                    ),
                                  ],
                                  child: Chip(
                                    visualDensity: VisualDensity.compact,
                                    avatar: const Icon(
                                      Icons.more_horiz,
                                      size: 15,
                                    ),
                                    label: const Text(
                                      'Inny wynik',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (limitReached) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.dangerSurface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colors.dangerText
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  'Osiągnięto dzienny limit ${WalletController.pepsiDailyLimit} zgłoszeń. Wróć jutro.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.dangerText,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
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
                            'Zapisano $_savedCount z $_total pozycji.',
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
