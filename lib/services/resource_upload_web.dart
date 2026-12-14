// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'cancel_token.dart';

// 只保留浏览器 File 引用。选文件时不把整份 PDF 转 Base64 或复制到 Dart 堆。
class BrowserResourceFile extends PlatformFile {
  BrowserResourceFile(this.file) : super(name: file.name, size: file.size);
  final html.File file;
}

Future<List<PlatformFile>> pickResourceFiles(
        List<String> extensions, bool multiple) =>
    _chooseFiles(extensions.map((ext) => '.$ext').join(','), multiple);

Future<List<BrowserResourceFile>> _chooseFiles(
    String accept, bool multiple) async {
  final input = html.FileUploadInputElement()
    ..accept = accept
    ..multiple = multiple
    ..style.display = 'none';
  final result = Completer<List<BrowserResourceFile>>();
  void finish() {
    if (!result.isCompleted) {
      result
          .complete((input.files ?? []).map(BrowserResourceFile.new).toList());
    }
  }

  final change = input.onChange.listen((_) => finish());
  final cancel = input.on['cancel'].listen((_) => finish());
  Timer? timer;
  final focus = html.window.onFocus.listen((_) {
    timer?.cancel();
    timer = Timer(const Duration(seconds: 1), finish);
  });
  try {
    html.document.body?.children.add(input);
    input.click();
    return await result.future;
  } finally {
    timer?.cancel();
    await change.cancel();
    await cancel.cancel();
    await focus.cancel();
    input.remove();
  }
}

/// 让浏览器解码和缩放照片。直接读 File，避免 WebKit 再次请求临时 Blob 地址。
Future<Uint8List?> pickCoursePhoto() async {
  final files = await _chooseFiles('image/*', false);
  if (files.isEmpty) return null;
  final file = files.single.file;
  if (file.size == 0 || file.size > 16 * 1024 * 1024) {
    throw const FormatException('请选择 16 MB 以内的照片');
  }
  final reader = html.FileReader();
  final done = reader.onLoadEnd.first;
  reader.readAsDataUrl(file);
  await done;
  final photo = html.ImageElement();
  final loaded = Completer<void>();
  photo.onLoad.first.then((_) => loaded.complete());
  photo.onError.first.then((_) =>
      loaded.completeError(const FormatException('图片无法打开，请选择 JPG 或 PNG')));
  photo.src = reader.result as String;
  await loaded.future.timeout(const Duration(seconds: 20));
  final w = photo.naturalWidth;
  final h = photo.naturalHeight;
  if (w < 8 || h < 8) throw const FormatException('照片尺寸太小');
  final scale = math.min(1.0, math.min(1200 / w, 1600 / h));
  final width = (w * scale).round();
  final height = (h * scale).round();
  final canvas = html.CanvasElement(width: width, height: height);
  canvas.context2D
    ..fillStyle = 'white'
    ..fillRect(0, 0, width, height)
    ..drawImageScaled(photo, 0, 0, width, height);
  final result = canvas.toDataUrl('image/jpeg', .9);
  return base64Decode(result.split(',').last);
}

Future<String?> sendResourceFiles(
    Uri uri,
    Map<String, String> headers,
    Map<String, String> fields,
    List<PlatformFile> files,
    List<PlatformFile> answers,
    CancelToken? cancellation,
    void Function(int, int, int, int)? progress) async {
  if (cancellation?.isCancelled == true) return '已取消上传';
  final body = html.FormData();
  fields.forEach(body.append);
  final all = [...files, ...answers];
  for (final file in all) {
    if (file is! BrowserResourceFile || file.size <= 0) return '请重新选择文件';
  }
  for (final file in files.cast<BrowserResourceFile>()) {
    body.appendBlob('files', file.file, file.name);
  }
  for (final file in answers.cast<BrowserResourceFile>()) {
    body.appendBlob('answer_files', file.file, file.name);
  }
  final xhr = html.HttpRequest()
    ..open('POST', uri.toString())
    ..timeout = 900000;
  headers.forEach(xhr.setRequestHeader);
  final result = Completer<String?>();
  void finish(String? message) {
    if (!result.isCompleted) result.complete(message);
  }

  void cancel() {
    xhr.abort();
    finish('已取消上传');
  }

  final subscriptions = <StreamSubscription>[
    xhr.upload.onProgress.listen((e) {
      if (result.isCompleted) return;
      final sent = e.loaded ?? 0;
      final total = e.total ?? 0;
      var index = 0;
      var remaining = sent;
      while (index < all.length - 1 && remaining > all[index].size) {
        remaining -= all[index++].size;
      }
      progress?.call(sent, total, index + 1, all.length);
    }),
    xhr.onLoad.listen((_) {
      final status = xhr.status ?? 0;
      try {
        final data = jsonDecode(xhr.responseText ?? '');
        if (status >= 200 &&
            status < 300 &&
            data is Map &&
            data['ok'] == true) {
          finish(null);
          return;
        }
        if (data is Map &&
            data['error'] is Map &&
            data['error']['message'] is String) {
          finish(data['error']['message'] as String);
          return;
        }
      } catch (_) {}
      finish('上传未确认，请先查看「我的上传」再重试');
    }),
    xhr.onError.listen((_) => finish('连接中断，请先查看「我的上传」再重试')),
    xhr.onAbort.listen((_) => finish('已取消上传')),
    xhr.onTimeout.listen((_) => finish('上传超时，请先查看「我的上传」再重试')),
  ];
  try {
    cancellation?.addListener(cancel);
    if (!result.isCompleted) xhr.send(body);
    return await result.future;
  } finally {
    cancellation?.removeListener(cancel);
    for (final item in subscriptions) {
      await item.cancel();
    }
  }
}
