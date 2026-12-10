import 'dart:convert';

/// Modular scripts for Turnstile-protected websites running in a visible WebView.
///
/// Security & compliance note:
/// These scripts NEVER bypass, solve, or auto-click Cloudflare Turnstile.
/// They only:
///  1. Pre-fill the visible form inputs from the user's local queue.
///  2. Observe the JSON returned by `window.fetch` after the user submits the form
///     so the result is persisted to SQLite immediately (preventing loss of one-time cards).
class WebViewScripts {
  WebViewScripts._();

  static const String bridgeHandlerName = 'zabkaBridge';

  static const String zabkaBalanceUrl = 'https://www.zabka.pl/karta-zabka/';
  static const String gameticonMondelezUrl = 'https://gameticon.com/mondelez/';

  /// Injected at AT_DOCUMENT_START on zabka.pl/karta-zabka/ to observe POST
  /// responses from `/wp-json/voucher-api/v1/data/{card_number}`.
  static const String zabkaBalanceHookJs = r'''
(function() {
  if (window.__zabkaBalanceHookInstalled) return;
  window.__zabkaBalanceHookInstalled = true;

  function emit(payload) {
    try {
      if (window.zabkaBridge && window.zabkaBridge.postMessage) {
        window.zabkaBridge.postMessage(JSON.stringify(payload));
      }
    } catch (e) {}
  }

  const originalFetch = window.fetch;
  if (typeof originalFetch === 'function') {
    window.fetch = async function(input, init) {
      const url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
      const response = await originalFetch.apply(this, arguments);
      try {
        const match = url.match(/\/wp-json\/voucher-api\/v1\/data\/(\d+)/i);
        if (match) {
          const cardNumber = match[1];
          const cloned = response.clone();
          const text = await cloned.text();
          let json = null;
          try { json = JSON.parse(text); } catch (_) {}
          emit({
            type: 'zabka_balance_response',
            cardNumber: cardNumber,
            status: response.status,
            data: json,
            rawText: json ? null : text.slice(0, 500)
          });
        }
      } catch (err) {
        emit({ type: 'bridge_error', source: 'zabka_balance', error: String(err) });
      }
      return response;
    };
  }
})();
''';

  /// Pre-fills the card number and 4-digit PIN inputs on zabka.pl/karta-zabka/.
  /// Does NOT click Turnstile or auto-submit — user confirms Turnstile visibly.
  static String buildZabkaFillJs({
    required String cardNumber,
    required String pin,
  }) {
    final encodedCard = jsonEncode(cardNumber);
    final encodedPin = jsonEncode(pin);
    return '''
(function() {
  const cardVal = $encodedCard;
  const pinVal = $encodedPin;

  function setInputValue(el, value) {
    if (!el) return false;
    const proto = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value');
    if (proto && proto.set) {
      proto.set.call(el, value);
    } else {
      el.value = value;
    }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    el.dispatchEvent(new Event('blur', { bubbles: true }));
    return true;
  }

  // Dismiss cookie banner if it covers the form.
  const cookieAccept = document.querySelector('#onetrust-accept-btn-handler, button[id*="accept"], .cmplz-accept');
  if (cookieAccept && cookieAccept.offsetParent !== null) {
    try { cookieAccept.click(); } catch (_) {}
  }

  let cardInput = document.querySelector(
    'input[name="card_number"], input[name*="card"], input[id*="card"], input[name*="numer"], input[placeholder*="numer" i], input[placeholder*="kart" i]'
  );
  let pinInput = document.querySelector(
    'input[name="pin_code"], input[name*="pin"], input[id*="pin"], input[placeholder*="pin" i], input[maxlength="4"]'
  );

  // Fallback: locate the voucher form and grab its first two text/tel/number/password inputs.
  if (!cardInput || !pinInput) {
    const voucherRoot = document.querySelector('.acf-voucher, .voucher, form[class*="voucher"], main form') || document;
    const candidates = Array.from(voucherRoot.querySelectorAll('input')).filter(el => {
      const t = (el.type || 'text').toLowerCase();
      return !['hidden', 'checkbox', 'radio', 'submit', 'button'].includes(t) &&
             !(el.name || '').includes('turnstile') &&
             !(el.name || '').includes('cf-');
    });
    if (!cardInput && candidates.length >= 1) cardInput = candidates[0];
    if (!pinInput && candidates.length >= 2) pinInput = candidates[1];
  }

  const cardOk = setInputValue(cardInput, cardVal);
  const pinOk = setInputValue(pinInput, pinVal);

  const target = cardInput || document.querySelector('.acf-voucher, .voucher');
  if (target && target.scrollIntoView) {
    target.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }

  return { cardFilled: cardOk, pinFilled: pinOk };
})();
''';
  }

  /// Injected at AT_DOCUMENT_START on gameticon.com/mondelez/ to observe POST
  /// responses from `/api/mondelez/redeem` BEFORE pagehide/DOM cleanup can clear the card.
  static const String gameticonRedeemHookJs = r'''
(function() {
  if (window.__gameticonRedeemHookInstalled) return;
  window.__gameticonRedeemHookInstalled = true;

  function emit(payload) {
    try {
      if (window.zabkaBridge && window.zabkaBridge.postMessage) {
        window.zabkaBridge.postMessage(JSON.stringify(payload));
      }
    } catch (e) {}
  }

  const originalFetch = window.fetch;
  if (typeof originalFetch === 'function') {
    window.fetch = async function(input, init) {
      const url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
      let submittedCode = null;
      try {
        if (init && typeof init.body === 'string') {
          const parsedReq = JSON.parse(init.body);
          if (parsedReq && typeof parsedReq.code === 'string') {
            submittedCode = parsedReq.code.trim();
          }
        }
      } catch (_) {}

      const response = await originalFetch.apply(this, arguments);
      try {
        if (/\/api\/mondelez\/redeem/i.test(url)) {
          const cloned = response.clone();
          const text = await cloned.text();
          let json = null;
          try { json = JSON.parse(text); } catch (_) {}
          emit({
            type: 'gameticon_redeem_response',
            code: submittedCode,
            status: response.status,
            data: json,
            rawText: json ? null : text.slice(0, 500)
          });
        }
      } catch (err) {
        emit({ type: 'bridge_error', source: 'gameticon_redeem', error: String(err) });
      }
      return response;
    };
  }
})();
''';

  /// Pre-fills the 7Days promo code input and consent checkbox on gameticon.com/mondelez/.
  /// Leaves Cloudflare Turnstile and form submission to the user.
  static String buildGameticonFillJs({required String code}) {
    final encodedCode = jsonEncode(code);
    return '''
(function() {
  const codeVal = $encodedCode;

  function setInputValue(el, value) {
    if (!el) return false;
    const proto = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value');
    if (proto && proto.set) {
      proto.set.call(el, value);
    } else {
      el.value = value;
    }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    el.dispatchEvent(new Event('blur', { bubbles: true }));
    return true;
  }

  let codeInput = document.querySelector(
    'input[name="code"], input[id*="code"], input[maxlength="64"], form input[type="text"]'
  );
  if (!codeInput) {
    const candidates = Array.from(document.querySelectorAll('form input')).filter(el => {
      const t = (el.type || 'text').toLowerCase();
      return !['hidden', 'checkbox', 'radio', 'submit', 'button'].includes(t) &&
             !(el.name || '').includes('turnstile') &&
             !(el.name || '').includes('cf-');
    });
    if (candidates.length > 0) codeInput = candidates[0];
  }

  const codeOk = setInputValue(codeInput, codeVal);

  const checkboxes = document.querySelectorAll('form input[type="checkbox"]');
  checkboxes.forEach(cb => {
    if (!cb.checked) {
      cb.checked = true;
      cb.dispatchEvent(new Event('change', { bubbles: true }));
      cb.dispatchEvent(new Event('input', { bubbles: true }));
    }
  });

  if (codeInput && codeInput.scrollIntoView) {
    codeInput.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }

  return { codeFilled: codeOk, checkboxesChecked: checkboxes.length };
})();
''';
  }
}
