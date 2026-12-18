package icu.wxxydouge.wxxy_pocket

import android.annotation.SuppressLint
import android.content.Context
import android.view.View
import android.webkit.GeolocationPermissions
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

internal class CampusNavigationFactory(
    private val permission: CampusLocationPermission,
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CampusNavigationView(context, permission, args as? String,
            MethodChannel(messenger, "wxxy/campus_navigation/$viewId"))
}

/**
 * 只提供本地 HTTPS 安全上下文。HTML 含压缩二进制，禁止按 UTF-8 转码。
 * 不暴露 Android JS 接口，位置由 WebView 标准 API 提供。
 */
@SuppressLint("SetJavaScriptEnabled")
private class CampusNavigationView(
    context: Context,
    private val permission: CampusLocationPermission,
    private val target: String?,
    private val channel: MethodChannel
) : PlatformView {
    private val origin = "https://appassets.androidplatform.net"
    private val page = "$origin/campus-navigation.html"
    private val assets = context.assets
    private val web = WebView(context)
    private var closed = false
    private var foreground = true
    private var generation = 0
    private var ready = false
    private var rendererGone = false

    private fun fail() {
        if (closed) return
        ready = false
        generation++
        channel.invokeMethod("failed", null)
    }

    private fun asset(name: String) = assets.open(
        FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/map/$name")
    )

    private fun local(request: WebResourceRequest): WebResourceResponse {
        val url = request.url.toString()
        if (request.method == "GET" && url == page && request.isForMainFrame) {
            return WebResourceResponse("text/html", "windows-1252", asset("campus-navigation.html"))
        }
        if (request.method == "GET" && url == "$origin/location-status" && !request.isForMainFrame) {
            val state = if (permission.enabled()) "on" else "off"
            return WebResourceResponse("text/plain", "utf-8", state.byteInputStream())
        }
        return WebResourceResponse("text/plain", "utf-8", 403, "Forbidden", emptyMap(), null)
    }

    private fun signal(event: String) {
        if (!closed && ready) web.evaluateJavascript(
            "window.dispatchEvent(new Event('campus:$event'))", null
        )
    }

    private fun intercept(url: String, gesture: Boolean): Boolean {
        if (url == page) return false
        if (gesture && ready && foreground && web.url == page && url == "$origin/open-location-settings") {
            permission.settings(true)
        }
        return true
    }

    init {
        web.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            setGeolocationEnabled(true)
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) =
                try { local(request) } catch (_: java.io.IOException) {
                    WebResourceResponse("text/plain", "utf-8", null)
                }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                intercept(request.url.toString(), request.hasGesture() && request.isForMainFrame)

            @Deprecated("Android 5 and 6")
            override fun shouldOverrideUrlLoading(view: WebView, url: String) =
                intercept(url, view.hitTestResult.type == WebView.HitTestResult.SRC_ANCHOR_TYPE)

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) fail()
            }

            // 渲染进程退出后 WebView 不能再使用，通知 Flutter 移除并在重试时创建新实例。
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                rendererGone = true
                fail()
                return true
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (closed || rendererGone || ready || url != page || view.url != page) return
                val script = runCatching { asset("campus-host.js").bufferedReader().use { it.readText() } }
                    .getOrElse { channel.invokeMethod("failed", null); return }
                val name = JSONObject.quote(target.orEmpty())
                view.evaluateJavascript("$script\nwindow.mountCampusMap($name)") { result ->
                    if (!closed && !rendererGone) {
                        ready = result == "true"
                        channel.invokeMethod(if (ready) "ready" else "failed", null)
                    }
                }
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onGeolocationPermissionsShowPrompt(
                source: String, callback: GeolocationPermissions.Callback
            ) {
                if (closed || !foreground || !ready || source.trimEnd('/') != origin || web.url != page) {
                    callback.invoke(source, false, false)
                    return
                }
                val session = ++generation
                permission.request { status ->
                    if (!closed && session == generation) {
                        val allow = foreground && web.url == page && status == "granted"
                        callback.invoke(source, allow, false)
                        if (!allow && foreground) {
                            when (status) {
                                "off" -> signal("location-disabled")
                                "approximate", "blocked" -> channel.invokeMethod("permission", status)
                            }
                        }
                    }
                }
            }

            override fun onGeolocationPermissionsHidePrompt() { generation++ }
        }
        channel.setMethodCallHandler { call, result ->
            if (rendererGone || closed) {
                result.success(null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "start" -> web.loadUrl(page)
                "pause" -> {
                    foreground = false
                    if (ready) web.evaluateJavascript(
                        "if(document.getElementById('gps')?.classList.contains('tracking')) " +
                            "document.getElementById('gps').click(); " +
                            "else window.dispatchEvent(new Event('campus:location-revoked'))", null
                    )
                    web.onPause()
                }
                "resume" -> {
                    foreground = true
                    web.onResume()
                    if (permission.enabled()) signal("location-enabled")
                    if (!permission.precise()) signal("location-revoked")
                }
                else -> { result.notImplemented(); return@setMethodCallHandler }
            }
            result.success(null)
        }
    }

    override fun getView(): View = web

    override fun dispose() {
        closed = true
        channel.setMethodCallHandler(null)
        if (!rendererGone) {
            web.stopLoading()
            web.webChromeClient = null
        }
        web.destroy()
    }
}
