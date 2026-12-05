package ru.deskus.messenger

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * Окно чата: виджет компании на весь экран в WebView.
 *
 * Виджет говорит со страницей сообщениями `postMessage` (как с сайтом). В
 * WebView родителя нет, поэтому мост ловит их в самой странице и пересылает
 * в приложение: `deskus-widget-state {open:false}` — пользователь закрыл чат.
 * Ссылки на другие сайты открываются в браузере, не внутри окна чата.
 */
class MessengerActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var webView: WebView
    private lateinit var spinner: ProgressBar
    private lateinit var errorBox: LinearLayout
    private lateinit var errorText: TextView
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private var bridgeInstalled = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val client = Deskus.client
        if (client == null) {
            finish()
            return
        }
        WindowCompat.setDecorFitsSystemWindows(window, false)

        val root = FrameLayout(this).apply { setBackgroundColor(Color.WHITE) }
        webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.setSupportMultipleWindows(false)
            setBackgroundColor(Color.WHITE)
        }
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, false)
        }
        webView.addJavascriptInterface(Bridge(), BRIDGE_NAME)
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(webView, BRIDGE_SCRIPT, setOf("*"))
            bridgeInstalled = true
        }
        webView.webViewClient = Client(client.host)
        webView.webChromeClient = Chrome()
        root.addView(webView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))

        spinner = ProgressBar(this).apply { isIndeterminate = true }
        root.addView(spinner, FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))

        errorText = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextColor(Color.DKGRAY)
            textSize = 16f
        }
        val retry = Button(this).apply {
            text = "Повторить"
            setOnClickListener { load() }
        }
        val close = Button(this).apply {
            text = "Закрыть"
            setOnClickListener { finish() }
        }
        errorBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(48, 48, 48, 48)
            addView(errorText)
            addView(retry)
            addView(close)
        }
        root.addView(errorBox, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))

        // Системные панели и клавиатура: окно чата не уходит под них (Android 15 рисует от края до края).
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            view.setPadding(bars.left, bars.top, bars.right, maxOf(bars.bottom, ime.bottom))
            WindowInsetsCompat.CONSUMED
        }
        setContentView(root)
        load()
    }

    private fun load() {
        showError(null)
        spinner.visibility = View.VISIBLE
        scope.launch {
            try {
                val (url, headers) = Deskus.client!!.messengerRequest(intent.getStringExtra(EXTRA_TICKET), intent.getStringExtra(EXTRA_VIEW))
                webView.loadUrl(url, headers)
            } catch (error: Exception) {
                spinner.visibility = View.GONE
                showError("Не удалось открыть чат поддержки.\n${error.message}")
            }
        }
    }

    private fun showError(text: String?) {
        errorText.text = text.orEmpty()
        errorBox.visibility = if (text == null) View.GONE else View.VISIBLE
        webView.visibility = if (text == null) View.VISIBLE else View.INVISIBLE
    }

    private fun onBridgeMessage(raw: String) {
        val json = runCatching { JSONObject(raw) }.getOrNull() ?: return
        if (json.optString("type") != "deskus-widget-state") return
        if (json.has("unread")) Deskus.publishUnread(json.optInt("unread"))
        if (json.has("open") && !json.optBoolean("open")) finish()
    }

    override fun finish() {
        super.finish()
        Deskus.refreshUnreadAsync()
    }

    override fun onDestroy() {
        scope.cancel()
        if (::webView.isInitialized) {
            webView.removeJavascriptInterface(BRIDGE_NAME)
            webView.destroy()
        }
        super.onDestroy()
    }

    @Deprecated("Activity без AndroidX: результат выбора файла — по-старому")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == FILE_REQUEST) {
            val uris = WebChromeClient.FileChooserParams.parseResult(resultCode, data)
            fileCallback?.onReceiveValue(uris)
            fileCallback = null
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    /** Мост: сообщения виджета из JavaScript. Вызывается не в главном потоке. */
    inner class Bridge {
        @JavascriptInterface
        fun postMessage(raw: String) {
            runOnUiThread { onBridgeMessage(raw) }
        }
    }

    private inner class Client(private val host: String) : WebViewClient() {
        private val ownHost = Uri.parse(host).host

        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val url = request.url
            if (url.host == ownHost || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data") return false
            // Чужие ссылки (статья на сайте, мессенджер) — в браузере или их приложении.
            runCatching { startActivity(Intent(Intent.ACTION_VIEW, url)) }
            return true
        }

        override fun onPageFinished(view: WebView, url: String?) {
            spinner.visibility = View.GONE
            // Старый WebView без скрипта «до загрузки» — мост ставим после неё.
            if (!bridgeInstalled) view.evaluateJavascript(BRIDGE_SCRIPT, null)
        }

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
            if (!request.isForMainFrame || response.statusCode < 400) return
            spinner.visibility = View.GONE
            showError(if (response.statusCode == 401) "Сессия чата истекла — откройте чат ещё раз." else "Чат поддержки сейчас недоступен.")
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (!request.isForMainFrame) return
            spinner.visibility = View.GONE
            showError("Нет связи с поддержкой. Проверьте интернет.")
        }
    }

    private inner class Chrome : WebChromeClient() {
        override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
            fileCallback?.onReceiveValue(null)
            fileCallback = callback
            return try {
                @Suppress("DEPRECATION")
                startActivityForResult(params.createIntent(), FILE_REQUEST)
                true
            } catch (error: Exception) {
                fileCallback = null
                false
            }
        }
    }

    /** Пуш пришёл, пока окно открыто: перезагрузить на разговоре из пуша. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        load()
    }

    companion object {
        /** Номер обращения (`T-1042`): окно откроется сразу на этом разговоре. */
        const val EXTRA_TICKET = "ru.deskus.messenger.TICKET"
        /** Экран, на котором открыть окно: "call" — звонок (кнопка «Позвонить» нативного окна). */
        const val EXTRA_VIEW = "ru.deskus.messenger.VIEW"
        private const val FILE_REQUEST = 4207
        private const val BRIDGE_NAME = "DeskusAndroid"
        private const val BRIDGE_SCRIPT = """
            (function () {
              if (window.__deskusBridge) return;
              window.__deskusBridge = true;
              window.addEventListener("message", function (event) {
                var data = event && event.data;
                if (!data || typeof data !== "object" || typeof data.type !== "string") return;
                if (data.type.indexOf("deskus-widget-") !== 0) return;
                try { window.DeskusAndroid.postMessage(JSON.stringify(data)); } catch (e) {}
              });
            })();
        """
    }
}
