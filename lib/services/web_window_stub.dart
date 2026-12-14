// 安卓 / iOS 端的「命名窗口」占位实现。
//
// Web 端见 `web_window_web.dart`（条件导入）。
//
// 安卓上不需要这个能力：充值页走 `RechargeWebViewPage` 内嵌 WebView，
// 所以这里只需要一个永不生效的兜底。

/// Web 端之外没有「命名窗口」这个概念，返回 false 表示不支持。
bool openNamedWindow(String url, String name) => false;

/// 安卓 / iOS 上没有「浏览器直接下载」这条路：文件走
/// [ResourceDownloadService] 落到本机目录，所以这里什么都不做。
void triggerBrowserDownload(String url) {}

void downloadJson(String name, String json) => throw UnsupportedError('仅限浏览器');

void releaseNamedWindow(String name, {bool close = false}) {}

void downloadCalendar(String name, String text) => throw UnsupportedError('仅限浏览器');
