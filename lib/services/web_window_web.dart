// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
//
// 在点击时获取窗口引用，跨域跳转后仍使用同一个句柄。
import 'dart:html' as html;
import 'dart:js_util' as js_util;

final _windows = <String, Object>{};

bool openNamedWindow(String url, String name) {
  try {
    if (url == 'about:blank') {
      final handle =
          js_util.callMethod<Object?>(html.window, 'open', [url, '_blank']);
      if (handle == null) return false;
      _windows[name] = handle;
      return true;
    }
    final handle = _windows[name];
    if (handle == null || js_util.getProperty<bool>(handle, 'closed')) {
      return false;
    }
    js_util.setProperty(handle, 'location', url);
    return true;
  } catch (_) {
    return false;
  }
}

void releaseNamedWindow(String name, {bool close = false}) {
  final handle = _windows.remove(name);
  if (!close || handle == null) return;
  try {
    js_util.callMethod<Object?>(handle, 'close', []);
  } catch (_) {}
}

/// 让浏览器直接下载一个地址（资源中心网页版用）。
///
/// 为什么不用 `location.href = url`：那会把当前页面导航走，用户下完文件
/// 还要自己按返回。这里塞一个隐藏 `<a download>` 点一下，浏览器按响应的
/// `Content-Disposition: attachment` 落到下载栏，页面留在原地。
/// 跨域时 `download` 属性会被忽略，但我们服务端本来就发附件头。
void triggerBrowserDownload(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw FormatException('下载地址无效');
  }
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', '')
    ..rel = 'noreferrer'
    ..style.display = 'none';
  try {
    html.document.body?.children.add(anchor);
    anchor.click();
  } finally {
    anchor.remove();
  }
}

/// 课表和外观方案仅在浏览器本地生成，不经过服务器。
void downloadJson(String name, String json) {
  _downloadText(name, json, 'application/json;charset=utf-8');
}

void downloadCalendar(String name, String text) {
  _downloadText(name, text, 'text/calendar;charset=utf-8');
}

void _downloadText(String name, String text, String type) {
  final blob = html.Blob([text], type);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..download = name
    ..style.display = 'none';
  try {
    html.document.body?.children.add(anchor);
    anchor.click();
  } finally {
    anchor.remove();
    // 等浏览器接手下载后再释放对象地址。
    Future<void>.delayed(
        const Duration(seconds: 30), () => html.Url.revokeObjectUrl(url));
  }
}
