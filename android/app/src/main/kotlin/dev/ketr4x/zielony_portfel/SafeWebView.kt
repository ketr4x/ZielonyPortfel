package dev.ketr4x.zielony_portfel

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class SafeWebViewFactory(
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val creationParams = args as? Map<String, Any?> ?: emptyMap()
        return SafeWebViewPlatformView(context, messenger, viewId, creationParams)
    }
}

class SafeWebViewPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    creationParams: Map<String, Any?>
) : PlatformView, MethodChannel.MethodCallHandler {

    companion object {
        const val VIEW_TYPE = "dev.ketr4x.zielony_portfel/safe_webview"
        private const val BRIDGE_NAME = "zabkaBridge"
        private const val DEFAULT_UA =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val container = FrameLayout(context).apply {
        layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        )
    }
    private val channel = MethodChannel(
        messenger,
        "dev.ketr4x.zielony_portfel/safe_webview_$viewId"
    )

    private var webView: WebView? = null
    private var currentUrl: String = (creationParams["initialUrl"] as? String) ?: ""
    private var hookScript: String = (creationParams["hookScript"] as? String) ?: ""
    private var isDisposed = false
    private var recoveryCount = 0

    init {
        channel.setMethodCallHandler(this)
        createAndAttachWebView(loadInitialUrl = currentUrl.isNotEmpty())
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun createAndAttachWebView(loadInitialUrl: Boolean) {
        if (isDisposed) return

        destroyCurrentWebView()

        val wv = WebView(context).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false)
            }
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                javaScriptCanOpenWindowsAutomatically = false
                setSupportMultipleWindows(false)
                loadWithOverviewMode = true
                useWideViewPort = true
                builtInZoomControls = false
                displayZoomControls = false
                cacheMode = WebSettings.LOAD_DEFAULT
                mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                userAgentString = DEFAULT_UA
            }
        }

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(wv, true)

        if (hookScript.isNotEmpty()) {
            wv.addJavascriptInterface(JsBridge(), BRIDGE_NAME)
        }
        wv.webChromeClient = WebChromeClient()
        wv.webViewClient = SafeClient()

        container.addView(wv)
        webView = wv

        if (loadInitialUrl && currentUrl.isNotEmpty()) {
            wv.loadUrl(currentUrl)
        }
    }

    private fun destroyCurrentWebView() {
        val existing = webView ?: return
        webView = null
        try {
            existing.stopLoading()
            existing.removeJavascriptInterface(BRIDGE_NAME)
            existing.webViewClient = WebViewClient()
            existing.webChromeClient = null
            container.removeView(existing)
            existing.destroy()
        } catch (_: Exception) {
            // Best-effort cleanup
        }
    }

    private fun injectHook(view: WebView?) {
        if (isDisposed || view == null || hookScript.isEmpty()) return
        try {
            view.evaluateJavascript(hookScript, null)
        } catch (_: Exception) {
        }
    }

    private inner class JsBridge {
        @JavascriptInterface
        fun postMessage(message: String) {
            if (isDisposed) return
            mainHandler.post {
                if (!isDisposed) {
                    channel.invokeMethod("onBridgeMessage", message)
                }
            }
        }
    }

    private inner class SafeClient : WebViewClient() {
        override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
            super.onPageStarted(view, url, favicon)
            if (isDisposed) return
            if (!url.isNullOrEmpty() && url != "about:blank") {
                currentUrl = url
            }
            injectHook(view)
            channel.invokeMethod("onPageStarted", url ?: "")
        }

        override fun onPageFinished(view: WebView?, url: String?) {
            super.onPageFinished(view, url)
            if (isDisposed) return
            injectHook(view)
            channel.invokeMethod("onPageFinished", url ?: "")
        }

        override fun onReceivedError(
            view: WebView?,
            request: WebResourceRequest?,
            error: WebResourceError?
        ) {
            super.onReceivedError(view, request, error)
            if (isDisposed) return
            if (request?.isForMainFrame == true) {
                val msg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    error?.description?.toString() ?: "Błąd ładowania strony"
                } else {
                    "Błąd ładowania strony"
                }
                channel.invokeMethod("onMainFrameError", msg)
            }
        }

        override fun onRenderProcessGone(
            view: WebView?,
            detail: RenderProcessGoneDetail?
        ): Boolean {
            if (isDisposed) return true
            recoveryCount++
            val didCrash = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                detail?.didCrash() ?: true
            } else {
                true
            }

            // CRITICAL: Always return true and recreate the WebView cleanly so Android
            // never kills the host application process with SIGTRAP.
            mainHandler.post {
                if (isDisposed) return@post
                createAndAttachWebView(loadInitialUrl = currentUrl.isNotEmpty())
                channel.invokeMethod(
                    "onRendererRecovered",
                    mapOf(
                        "didCrash" to didCrash,
                        "count" to recoveryCount
                    )
                )
            }
            return true
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (isDisposed) {
            result.success(null)
            return
        }
        when (call.method) {
            "loadUrl" -> {
                val url = call.argument<String>("url") ?: ""
                if (url.isNotEmpty()) {
                    currentUrl = url
                    val wv = webView
                    if (wv == null) {
                        createAndAttachWebView(loadInitialUrl = true)
                    } else {
                        wv.loadUrl(url)
                    }
                }
                result.success(null)
            }

            "runJavaScript" -> {
                val script = call.argument<String>("script") ?: ""
                if (script.isNotEmpty()) {
                    try {
                        webView?.evaluateJavascript(script, null)
                    } catch (_: Exception) {
                    }
                }
                result.success(null)
            }

            "reload" -> {
                val wv = webView
                if (wv == null && currentUrl.isNotEmpty()) {
                    createAndAttachWebView(loadInitialUrl = true)
                } else {
                    wv?.reload()
                }
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    override fun getView(): View = container

    override fun dispose() {
        isDisposed = true
        channel.setMethodCallHandler(null)
        mainHandler.removeCallbacksAndMessages(null)
        try {
            CookieManager.getInstance().flush()
        } catch (_: Exception) {
        }
        destroyCurrentWebView()
    }
}
