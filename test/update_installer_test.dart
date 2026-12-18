import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/update_installer.dart';

/// 应用内更新的下载环节：只测「不该继续的时候会不会硬着头皮往下走」。
///
/// 真正的安装动作（open_filex 拉起系统安装器）只能在真机上验，
/// 这里不碰它 —— 这些用例都保证在 OpenFilex.open 之前就返回。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test 的 binding 会把 HttpClient 换成「永远回 400」的假实现，
  // 不关掉就连不上本地测试服务器。
  HttpOverrides.global = null;

  late Directory tmp;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('update_test_');
    // path_provider 在测试环境没有实现，按老 method channel 协议打个桩。
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        switch (call.method) {
          case 'getTemporaryDirectory':
          case 'getApplicationDocumentsDirectory':
            return tmp.path;
        }
        return null;
      },
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), null);
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<HttpServer> serve(void Function(HttpRequest) handler) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      handler(req);
    });
    return server;
  }

  test('服务器 404 → downloadFailed（不尝试安装）', () async {
    final server = await serve((req) {
      req.response.statusCode = 404;
      req.response.close();
    });
    final progress = ValueNotifier<double>(0);
    final result = await UpdateInstaller.downloadAndInstall(
      uri: Uri.parse('http://127.0.0.1:${server.port}/app.apk'),
      progress: progress,
      isCancelled: () => false,
    );
    expect(result, UpdateInstallResult.downloadFailed);
    await server.close(force: true);
  });

  test('200 但只有一段 HTML（被网关拦下）→ downloadFailed', () async {
    final server = await serve((req) {
      req.response.headers.contentType = ContentType.html;
      req.response.write('<html><body>blocked</body></html>');
      req.response.close();
    });
    final progress = ValueNotifier<double>(0);
    final result = await UpdateInstaller.downloadAndInstall(
      uri: Uri.parse('http://127.0.0.1:${server.port}/app.apk'),
      progress: progress,
      isCancelled: () => false,
    );
    expect(result, UpdateInstallResult.downloadFailed);
    await server.close(force: true);
  });

  test('已知大小时下载进度随接收更新，中途取消清理临时文件', () async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    final result = await HttpOverrides.runZoned(
      () => UpdateInstaller.downloadAndInstall(
        uri: Uri.parse('https://example.invalid/app.apk'),
        progress: progress,
        isCancelled: () => progress.value > 0,
      ),
      createHttpClient: (_) => _ChunkClient(),
    );
    expect(progress.value, greaterThan(0));
    expect(progress.value, lessThan(1));
    expect(result, UpdateInstallResult.cancelled);
    expect(tmp.listSync(), isEmpty);
  });

  test('服务器卡住时取消，立即断开并清理未下载完的文件', () async {
    final cancelled = ValueNotifier(false);
    final progress = ValueNotifier<double>(0);
    addTearDown(cancelled.dispose);
    addTearDown(progress.dispose);
    final server = await serve((req) {
      req.response.bufferOutput = false;
      req.response.contentLength = 1024 * 1024;
      req.response.add(List.filled(128 * 1024, 0));
      req.response.flush();
    });
    addTearDown(() => server.close(force: true));
    progress.addListener(() => cancelled.value = true);
    final result = await UpdateInstaller.downloadAndInstall(
      uri: Uri.parse('http://127.0.0.1:${server.port}/app.apk'),
      progress: progress,
      isCancelled: () => cancelled.value,
      cancellation: cancelled,
    ).timeout(const Duration(seconds: 4));
    expect(progress.value, greaterThan(0));
    expect(result, UpdateInstallResult.cancelled);
    expect(tmp.listSync(), isEmpty);
  });

  test('下载只收到部分数据就停止响应，空闲超时后清理残包', () async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    final server = await serve((req) {
      req.response.bufferOutput = false;
      req.response.contentLength = 1024 * 1024;
      req.response.add(List.filled(128 * 1024, 0));
      req.response.flush();
    });
    addTearDown(() => server.close(force: true));
    final result = await UpdateInstaller.downloadAndInstall(
      uri: Uri.parse('http://127.0.0.1:${server.port}/app.apk'),
      progress: progress,
      isCancelled: () => false,
      idleTimeout: const Duration(seconds: 1),
    ).timeout(const Duration(seconds: 5));
    expect(progress.value, greaterThan(0));
    expect(result, UpdateInstallResult.downloadFailed);
    expect(tmp.listSync(), isEmpty);
  });

  test('用户一上来就取消 → cancelled，不下载完也不安装', () async {
    var hits = 0;
    final server = await serve((req) {
      hits++;
      req.response.write('x' * 4096);
      req.response.close();
    });
    final progress = ValueNotifier<double>(0);
    final result = await UpdateInstaller.downloadAndInstall(
      uri: Uri.parse('http://127.0.0.1:${server.port}/app.apk'),
      progress: progress,
      isCancelled: () => true,
    );
    expect(result, UpdateInstallResult.cancelled);
    await server.close(force: true);
    expect(hits, lessThanOrEqualTo(1));
  });
}

// 真实 TCP 可能将多次写入合并，导致测试看不到中间进度。
// 只替换本用例的传输层，写盘、进度更新、取消和清理都走真实实现。
class _ChunkClient implements HttpClient {
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _ChunkRequest();
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ChunkRequest implements HttpClientRequest {
  @override
  HttpHeaders get headers => _Headers();
  @override
  Future<HttpClientResponse> close() async => _ChunkResponse();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ChunkResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _ChunkResponse()
      : super(
            Stream.fromIterable([List.filled(4096, 0), List.filled(4096, 0)]));
  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => 8192;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
