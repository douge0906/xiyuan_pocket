import 'dart:async';
import 'dart:io';
import 'campus/jwgl_client.dart' show CampusException;
import 'campus/campus_session.dart';
import 'campus/cas_client.dart';
import 'campus/webvpn.dart';
import 'course_evaluation.dart';

/// Transfer an idle connection to the next visit, never to two pages at once.
/// The next owner still has to fetch a fresh task list from school.
class CourseSessionSlot {
  CoursePortal? _idle;
  Timer? _timer;
  int? _epoch;
  void clear() {
    _timer?.cancel();
    _idle?.close();
    _idle = null;
  }

  void put(CoursePortal portal, int epoch) {
    clear();
    if (!portal.connected || portal.owner.isEmpty) {
      portal.close();
      return;
    }
    _idle = portal;
    _epoch = epoch;
    _timer = Timer(const Duration(minutes: 3), clear);
  }

  CoursePortal? take(String owner, int epoch) {
    final idle = _idle;
    if (idle == null ||
        !idle.connected ||
        idle.owner != owner ||
        _epoch != epoch) {
      clear();
      return null;
    }
    _idle = null;
    _timer?.cancel();
    return idle;
  }
}

/// One isolated, in-memory session per evaluation page. Never forward a
/// credential to a redirect or use the general campus cookie jar for APIs.
class CoursePortal {
  static const origin = 'https://webvpn.cwxu.edu.cn';
  static const root =
      '/https/77726476706e69737468656265737421faef5b90252a265369109ce29d51367b7068';
  static const service = 'https://jxzlbz.cwxu.edu.cn:443/cas/toUrl?type=pc';
  static bool allows(Uri u) =>
      u.scheme == 'https' &&
      u.host == 'webvpn.cwxu.edu.cn' &&
      u.port == 443 &&
      u.userInfo.isEmpty &&
      (u.path.startsWith('$root/') ||
          u.path == "${root.replaceFirst('/https/', '/https-443/')}/cas/toUrl");

  CampusSession _http = CampusSession(timeout: const Duration(seconds: 30));
  CampusSession? _auth;
  bool _closed = false;
  String _token = '';
  String owner = '';
  bool get connected => _token.isNotEmpty;
  void close() {
    _closed = true;
    _token = '';
    _auth?.close();
    _http.close();
  }

  Future<void> login(String account, String password,
      {void Function(String)? onStage}) async {
    void stage(String label) {
      if (_closed) throw '已停止连接。';
      onStage?.call(label);
    }

    stage('正在登录统一身份认证');
    // Isolate old parallel queries and gateway cookies from the new login.
    _http.close();
    _http = CampusSession(timeout: const Duration(seconds: 30));
    _token = '';
    final session = _auth = CampusSession(urlRewrite: WebVpn.wrapUrl);
    try {
      final login = await CasClient.login(session, account, password,
          service: WebVpn.loginService);
      if (!login.ok || login.tgt == null) {
        throw switch (login.status) {
          CasClient.badCredential => '学号或密码有误，请在「我的」更新账号。',
          CasClient.networkError => '统一认证连接异常，请稍后重试。',
          CasClient.throttled => '登录过于频繁，请稍等几秒再试。',
          CasClient.locked => '学校账号已临时锁定，请稍后再试。',
          _ => '统一认证未完成，请稍后重试。'
        };
      }
      stage('正在连接校园 VPN');
      final vpnError = await WebVpn.login(session, login.tgt!);
      if (vpnError != null) throw '校园 $vpnError，请稍后重试。';
      stage('正在获取教评登录凭据');
      final cookie = session.cookies[WebVpn.ticketCookie];
      if (cookie == null || cookie.isEmpty) throw '未取得学校 WebVPN 会话。';
      final response = await session.postForm(
          '${CasClient.casBase}/lyuapServer/v1/tickets/${login.tgt}',
          {'service': service},
          headers: {'Referer': '${CasClient.casBase}/'});
      final ticket = CampusSession.tryJson(response.body)?['ticket'] ??
          response.body.trim();
      if (ticket is! String || !ticket.startsWith('ST-')) throw '未取得学校评教凭据。';
      _http.importCookies({WebVpn.ticketCookie: cookie});
      var uri = Uri.parse('$origin$root/cas/toUrl')
          .replace(queryParameters: {'type': 'pc', 'ticket': ticket});
      for (var i = 0; i < 6 && allows(uri); i++) {
        final code = uri.queryParameters['userToken'];
        if (code != null &&
            code.isNotEmpty &&
            uri.path == '$root/login/caslogin') {
          stage('正在登录教学质量保障系统');
          final auth =
              await _request('manage/cas/doLogin', {'userToken': code});
          final token = auth['data']?['accessToken'];
          if (token is! String || token.isEmpty) break;
          if (_closed) throw '已停止连接。';
          _token = token;
          owner = account;
          return;
        }
        stage('正在进入教学质量保障系统（第 ${i + 1} 次跳转）');
        final hop = await _http.get(uri.toString(), followRedirects: false);
        CourseResponse.checkStatus(hop);
        if (hop.location == null) break;
        uri = uri.resolve(hop.location!);
      }
      throw '学校评教认证跳转未完成，请重新连接。';
    } finally {
      _auth = null;
      session.close();
    }
  }

  Future<JsonMap> _request(String path, Map<String, String> query,
      [List<JsonMap>? body]) async {
    final uri = Uri.parse('$origin$root/api/$path')
        .replace(queryParameters: query.isEmpty ? null : query);
    if (!allows(uri)) throw '评教地址不正确。';
    final token = _token;
    final transport = _http;
    final headers = {
      'Referer': '$origin$root/xssy/',
      'Origin': origin,
      if (connected) 'Authorization': 'Bearer$_token'
    };
    final response = body == null
        ? await _http.postRaw(uri.toString(), '',
            headers: headers, followRedirects: false)
        : await _http.postJson(uri.toString(), body,
            headers: headers, followRedirects: false);
    if (_closed || transport != _http || token != _token) {
      throw const CourseSessionExpired();
    }
    try {
      return CourseResponse.decode(response, session: token.isNotEmpty);
    } on CourseSessionExpired {
      if (token == _token) _token = '';
      rethrow;
    }
  }

  Future<JsonMap> read(String endpoint,
      [Map<String, String> query = const {}]) async {
    if (!connected) throw '请先连接学校。';
    final path =
        endpoint == 'sysparam' ? 'manage/sysparam/page' : 'xspj/xspj/$endpoint';
    final token = _token;
    final transport = _http;
    return CourseResponse.read(endpoint, () async {
      if (_closed || transport != _http || token != _token) {
        throw const CourseSessionExpired();
      }
      final json = await _request(path, query);
      if (_closed || transport != _http || token != _token) {
        throw const CourseSessionExpired();
      }
      final data = json['data'];
      if (data is! JsonMap || data['pageData'] == null) {
        throw const CourseReadError('学校返回的数据不完整，请稍后刷新。');
      }
      return data;
    });
  }

  Future<void> save(List<JsonMap> body, {required bool ranking}) async {
    if (!connected || body.isEmpty) throw '请刷新后重试。';
    await _request(
        'xspj/xspj/${ranking ? "saveStudentRankGrad" : "saveStudentComment"}',
        {},
        body);
  }
}

class CourseSessionExpired implements Exception {
  const CourseSessionExpired({this.redirected = false});
  final bool redirected;
}

/// No server text, URL, ticket or response body is shown to the user.
class CourseReadError implements Exception {
  const CourseReadError(this.message, {this.transient = false});
  final String message;
  final bool transient;
}

class CourseResponse {
  static void checkStatus(CampusResponse response) {
    final status = response.statusCode;
    if (status == 429) throw const CourseReadError('学校限制了访问频率，请稍后再试。');
    if (status >= 500 || status == 408) {
      throw CourseReadError('学校服务繁忙（HTTP $status），请稍后再试。',
          transient: const {502, 503, 504, 408}.contains(status));
    }
  }

  static JsonMap decode(CampusResponse response, {required bool session}) {
    checkStatus(response);
    final json = CampusSession.tryJson(response.body);
    if (response.statusCode >= 300 && response.statusCode < 400) {
      final location = response.location?.trim() ?? '';
      final target = Uri.tryParse(location);
      // Never follow a redirect with a bearer token or a submission body.
      // A VPN can redirect to its root, a wrapped login, or the CAS portal.
      final trusted = target != null &&
          target.userInfo.isEmpty &&
          (!target.hasScheme || target.scheme == 'https') &&
          (!target.hasPort || target.port == 443) &&
          (!target.hasAuthority ||
              {
                Uri.parse(CoursePortal.origin).host,
                Uri.parse(CoursePortal.service).host,
                Uri.parse(CasClient.casBase).host
              }.contains(target.host));
      if (session &&
          trusted &&
          const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        throw const CourseSessionExpired(redirected: true);
      }
      throw const CourseReadError('学校返回了无法确认的跳转，已停止连接。请稍后刷新。');
    }
    if (response.statusCode == 401 ||
        const {'401', '403', '21327', '21325'}
            .contains(json?['code']?.toString())) {
      if (session) throw const CourseSessionExpired();
      throw const CourseReadError('学校登录凭据失效，请重新连接。');
    }
    if (response.statusCode != 200) {
      throw CourseReadError('学校网页响应异常（HTTP ${response.statusCode}），请稍后再试。');
    }
    if (json == null) {
      throw const CourseReadError('学校网页未返回有效数据，请稍后再试。', transient: true);
    }
    if (json['code'].toString() != '200') {
      throw const CourseReadError('学校未确认本次请求，请刷新核对。');
    }
    return json;
  }

  // Never replay CAS tickets, login requests or saves. Retry only a quick
  // transient failure on one of these side-effect-free queries.
  static const _queries = {
    'getXspjtask',
    'getAlreadyRankGradCourses',
    'getXspjRankGradCourses',
    'getXspjRankGrad',
    'getXspjTindexSystem',
    'sysparam',
    'getevaluateResultId'
  };
  static Future<JsonMap> read(
      String endpoint, Future<JsonMap> Function() request) async {
    final elapsed = Stopwatch()..start();
    try {
      return await request();
    } catch (e) {
      final transient = e is CourseReadError && e.transient ||
          e is HttpException ||
          e is SocketException ||
          (e is CampusException && e.message.startsWith('网络不可达'));
      if (!transient ||
          !_queries.contains(endpoint) ||
          elapsed.elapsed >= const Duration(seconds: 10)) {
        rethrow;
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    return request();
  }

  static String describe(Object error, String stage) {
    if (error is String) return error;
    final where = stage.replaceFirst('正在', '');
    String reason;
    if (error is CourseReadError) {
      reason = error.message;
    } else if (error is TimeoutException ||
        error is CampusException && error.message.contains('超时')) {
      reason = '学校网页响应超时，请稍后重试。';
    } else if (error is CourseSessionExpired) {
      reason =
          error.redirected ? '学校仍在跳转，未取得数据。请稍后刷新或在学校网页核对。' : '学校登录已失效，请重新连接。';
    } else if (error is CampusException || error is IOException) {
      reason = '连接中断，请检查网络后重试。';
    } else if (error is FormatException ||
        error is TypeError ||
        error is StateError) {
      reason = '学校返回的数据格式异常，请刷新核对。';
    } else {
      reason = '暂时无法读取学校数据，请稍后重试。';
    }
    return '$where失败，$reason';
  }
}
