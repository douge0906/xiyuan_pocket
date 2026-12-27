import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// 缩略图独立请求，不从登录客户端复制 Cookie、认证头或重定向。
class CainiaoPhoto {
  static const _maxBytes = 4 * 1024 * 1024;

  static Uri? trustedUri(String raw) {
    final value = raw.trim();
    final uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        uri.host.isEmpty) {
      return null;
    }
    const sources = ['alicdn.com', 'cainiao.com', 'taobao.com', 'tbcdn.cn'];
    if (!sources
        .any((host) => uri.host == host || uri.host.endsWith('.$host'))) {
      return null;
    }
    return uri;
  }

  static Future<Uint8List?> load(String raw) async {
    final uri = trustedUri(raw);
    if (uri == null) return null;
    final client = http.Client();
    try {
      return await _read(client, uri).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<Uint8List?> _read(http.Client client, Uri uri) async {
    final response =
        await client.send(http.Request('GET', uri)..followRedirects = false);
    final type = response.headers['content-type']?.toLowerCase() ?? '';
    if (response.statusCode != 200 ||
        (type.isNotEmpty && !type.startsWith('image/')) ||
        (response.contentLength ?? 0) > _maxBytes) {
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxBytes) return null;
      bytes.add(chunk);
    }
    return bytes.isEmpty ? null : bytes.takeBytes();
  }
}
