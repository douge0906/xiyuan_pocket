import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;

import 'package:http/http.dart' as http;

/// 淘宝网页登录的结果分支。
enum CainiaoLoginStage {
  /// 登录完成，cookie 罐里已经有 `cookie2` 和 `unb`。
  done,

  /// 账号下挂了多个淘宝账号，需要用户选一个。
  needSelect,

  /// 触发风控：必须去 WebView 里人工完成验证。
  riskCheck,

  /// 业务失败（验证码错误、手机号格式、发送次数上限…）。
  failed,
}

class CainiaoLoginAccount {
  const CainiaoLoginAccount({
    required this.uniqId,
    required this.nick,
    required this.avatar,
    required this.lastActive,
  });

  final String uniqId;
  final String nick;
  final String avatar;
  final String lastActive;
}

class CainiaoLoginResult {
  const CainiaoLoginResult.done()
      : stage = CainiaoLoginStage.done,
        message = '',
        accounts = const [],
        riskUrl = null;

  const CainiaoLoginResult.needSelect(this.accounts)
      : stage = CainiaoLoginStage.needSelect,
        message = '',
        riskUrl = null;

  const CainiaoLoginResult.riskCheck(this.riskUrl)
      : stage = CainiaoLoginStage.riskCheck,
        message = '',
        accounts = const [];

  const CainiaoLoginResult.failed(this.message)
      : stage = CainiaoLoginStage.failed,
        accounts = const [],
        riskUrl = null;

  final CainiaoLoginStage stage;
  final String message;
  final List<CainiaoLoginAccount> accounts;
  final String? riskUrl;

  bool get ok => stage == CainiaoLoginStage.done;
}

/// 只向界面提供本地描述，不把包含临时票据的 URL、异常详情或网页传给用户。
class CainiaoLoginException implements Exception {
  const CainiaoLoginException(this.message);
  final String message;
}

/// 淘宝 H5 短信登录。
///
/// 流程与上游 `TaobaoLoginClient` 一致，只做短信验证码登录这一条路：
///
/// ```
/// ① GET  login.m.taobao.com/havanaone/login/login.htm   拿 csrfId + cookies
/// ② POST .../sms/sendSms.do                               发验证码（拿 smsToken）
/// ③ POST .../sms/login.do                                 提交验证码
/// ④ 逐跳 GET 302 链（不自动跟随）收 Set-Cookie
/// ⑤ 可能被带到 multiAccountSelect.htm → 解析账号 → 选一个再走 302 链
/// ⑥ 结束条件：cookie2 与 unb 都有，否则视为没登成
/// ```
///
/// 任何一步出现 `iv/verify_modes` 或页面里的风控脚本，都返回
/// [CainiaoLoginStage.riskCheck]，由页面切到 WebView 让用户自己过。
class CainiaoLoginClient {
  CainiaoLoginClient({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const String _loginPageUrl =
      'https://login.m.taobao.com/havanaone/login/login.htm'
      '?bizEntrance=taobao_h5&bizName=taobao&loginFrom=wap_tb';
  static const String _sendSmsUrl =
      'https://login.m.taobao.com/havanaone/loginLegacy/sms/sendSms.do'
      '?bizEntrance=taobao_h5&bizName=taobao';
  static const String _loginUrl =
      'https://login.m.taobao.com/havanaone/loginLegacy/sms/login.do'
      '?bizEntrance=taobao_h5&bizName=taobao';

  static const String _loginUa =
      'Mozilla/5.0 (Linux; Android 6.0; Nexus 5 Build/MRA58N) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/128.0.0.0 Mobile Safari/537.36';

  static final webLoginUri = Uri.parse(_loginPageUrl);
  static const _invalidLink = '淘宝登录跳转异常，请改用网页登录';
  static const _unknownResult = '无法识别淘宝登录结果，请改用网页登录';

  static String failureMessage(Object error) {
    if (error is CainiaoLoginException) return error.message;
    if (error is TimeoutException) return '淘宝响应超时，请稍后重试';
    if (error is http.ClientException || error is IOException) {
      return '网络连接失败，请稍后重试';
    }
    if (error is FormatException) return _invalidLink;
    return _unknownResult;
  }

  final Map<String, String> _jar = {};
  Uri _page = webLoginUri;

  /// 换号码、重新发码或选择从淘宝网页独立登录时，丢弃上次流程的中间状态。
  void reset() {
    _jar.clear();
    _page = webLoginUri;
    _csrf = '';
    _smsToken = '';
    _lastLoginBody = '';
    _selectReturnUrl = '';
    _lastRiskUrl = null;
  }

  String _csrf = '';
  String _smsToken = '';
  String _lastLoginBody = '';
  String _selectReturnUrl = '';
  String? _lastRiskUrl;

  /// 最近一次 [verifySms] 的原始响应体，交给 [continueAfterVerify] 收尾。
  String get lastLoginBody => _lastLoginBody;

  /// 最近一次解析多账号页得到的收尾地址（continue.htm?...contextToken=）。
  String get selectReturnUrl => _selectReturnUrl;

  /// 风控页地址（只有进入 [CainiaoLoginStage.riskCheck] 后有值）。
  String? get lastRiskUrl => _lastRiskUrl;

  /// 当前罐子（登录完成后就是淘宝会话）。
  Map<String, String> get cookies => Map.of(_jar);

  String get _cookieHeader =>
      _jar.entries.map((e) => '${e.key}=${e.value}').join('; ');

  void _absorb(http.Response resp) {
    final header = resp.headers['set-cookie'];
    if (header == null || header.isEmpty) return;
    final parts = header.split(RegExp(r',\s*(?=[A-Za-z0-9_\-]+=)'));
    for (final part in parts) {
      final head = part.split(';').first.trim();
      final eq = head.indexOf('=');
      if (eq <= 0) continue;
      final k = head.substring(0, eq).trim();
      final v = head.substring(eq + 1).trim();
      if (k.isEmpty) continue;
      if (v.isEmpty || v == 'deleted') {
        _jar.remove(k);
      } else {
        _jar[k] = v;
      }
    }
  }

  static bool trustedLoginUri(Uri uri) =>
      uri.scheme == 'https' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      (uri.host == 'taobao.com' || uri.host.endsWith('.taobao.com'));

  Uri _next(String location) {
    final raw = location.trim().replaceAll('&amp;', '&');
    final uri = Uri.tryParse(raw);
    if (uri == null || raw.isEmpty) {
      throw const CainiaoLoginException(_invalidLink);
    }
    final next = _page.resolveUri(uri);
    if (!trustedLoginUri(next)) {
      throw const CainiaoLoginException(_invalidLink);
    }
    return next;
  }

  void _receive(http.Response response, Uri page) {
    _page = page;
    final status = response.statusCode;
    if (status == 429) {
      throw const CainiaoLoginException('操作过于频繁，请稍后再试');
    }
    if (status == 403 || status == 401) {
      throw const CainiaoLoginException('淘宝需要重新验证，请改用网页登录');
    }
    if (status < 200 || status >= 400) {
      throw const CainiaoLoginException('淘宝登录服务暂时不可用，请稍后重试');
    }
    _absorb(response);
  }

  static String _text(http.Response response) =>
      utf8.decode(response.bodyBytes, allowMalformed: true);

  /// 逐跳解析真实来源页的相对地址。验证链接原样留给用户，不在后台访问。
  Future<String> _get(String url, {int maxHops = 5}) async {
    var current = _next(url);
    for (var hops = 0;; hops++) {
      if (_isRiskUrl(current)) {
        _lastRiskUrl = current.toString();
        return '';
      }
      if (hops > maxHops) throw const CainiaoLoginException(_invalidLink);
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers.addAll({'Cookie': _cookieHeader, 'User-Agent': _loginUa});
      final resp = await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      _receive(resp, current);
      final location = resp.headers['location'];
      if (location == null || location.isEmpty) return _text(resp);
      current = _next(location);
    }
  }

  /// 只接受本次网页独立返回的完整会话，不能用前一次短信请求的残留字段凑齐。
  bool acceptWebSession(Iterable<String> headers) {
    final fresh = <String, String>{};
    for (final part in headers.join(';').split(';')) {
      final item = part.trim();
      final i = item.indexOf('=');
      if (i <= 0) continue;
      final k = item.substring(0, i).trim();
      final v = item.substring(i + 1).trim();
      if (k.isEmpty) continue;
      if (v.isEmpty || v == 'deleted') {
        fresh.remove(k);
      } else {
        fresh[k] = v;
      }
    }
    if ((fresh['cookie2'] ?? '').isEmpty || (fresh['unb'] ?? '').isEmpty) {
      return false;
    }
    reset();
    _jar.addAll(fresh);
    return true;
  }

  /// 当前是否会话完整（cookie2 与 unb 同时存在）。
  bool get hasSession =>
      (_jar['cookie2'] ?? '').isNotEmpty && (_jar['unb'] ?? '').isNotEmpty;

  bool _isRiskUrl(Uri uri) =>
      uri.path.contains('/iv/verify_modes') ||
      (uri.host == 'passport.taobao.com' && uri.path.startsWith('/iv/'));

  bool _isRiskPage(String body) =>
      body.contains('window.ivModel') || body.contains('list_strategy_tpl');

  // ------------------------------------------------------------- 发送验证码

  /// 打开登录页拿 csrf。
  Future<String?> openLoginPage() async {
    final html = await _get(_loginPageUrl);
    if (_lastRiskUrl != null || _isRiskPage(html)) {
      return '淘宝需要重新验证，请改用网页登录';
    }
    final m = RegExp(r'"csrfId"\s*:\s*"([0-9a-f]+)"').firstMatch(html) ??
        RegExp(r'''_csrf["'=:\s]+([0-9a-f]{32})''').firstMatch(html);
    _csrf = m?.group(1) ?? '';
    return null;
  }

  Map<String, String> _commonFields() => {
        'isIframe': 'false',
        'banThirdPartyCookie': 'false',
        'documentReferer': '',
        'defaultView': 'sms',
        'ua': '',
        'umidGetStatusVal': '',
        'screenPixel': '399x683',
        'navlanguage': 'zh-CN',
        'navUserAgent': _loginUa,
        'navPlatform': 'Linux armv8l',
        'hitRSA2048Gray': 'true',
        'bizEntrance': 'taobao_h5',
        'bizName': 'taobao',
        '_csrf': _csrf,
        'lang': 'zh_CN',
        'umidToken': '',
        'umidTag': 'NOT_INIT',
        'weiBoMpBridge': '',
        'jsVersion': '0.10.37',
        'deviceId': _jar['cna'] ?? '',
        'pageTraceId': '215046e1${DateTime.now().millisecondsSinceEpoch}a324ad',
      };

  Future<http.Response> _post(String url, Map<String, String> form) async {
    // 关掉自动跟随：http 包跟 302 时不会把每一跳的 Set-Cookie 交给这里，
    // 登录后的 cookie2 / unb 就丢了。这里手动收跳，每跳都 _absorb。
    final req = http.Request('POST', Uri.parse(url))
      ..followRedirects = false
      ..headers.addAll({
        'Cookie': _cookieHeader,
        'User-Agent': _loginUa,
        'Origin': 'https://login.m.taobao.com',
        'Referer': _loginPageUrl,
        'Content-Type': 'application/x-www-form-urlencoded',
      })
      ..bodyFields = form;
    final resp = await _http
        .send(req)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    // 发码也可能轮换会话。下一次提交必须使用与短信令牌同一轮的 Cookie。
    _receive(resp, req.url);
    return resp;
  }

  /// 发送短信验证码。成功返回 null，失败返回给用户看的中文原因。
  Future<String?> sendSms(String phone) async {
    reset();
    final openError = await openLoginPage();
    if (openError != null) return openError;
    if (_csrf.isEmpty) return '淘宝登录页暂时无法打开，请稍后重试';
    final resp = await _post(_sendSmsUrl, {
      ..._commonFields(),
      'phoneCode': '86',
      'loginId': phone,
      'loginId2': '',
      'countryCode': 'CN',
      'codeLength': '4',
    });
    final text = _text(resp);
    if (_isRiskPage(text) || (resp.headers['location'] ?? '').isNotEmpty) {
      return '淘宝需要重新验证，请改用网页登录';
    }
    if (_jsonString(text, 'hasError') == 'true' ||
        _jsonString(text, 'titleMsg').isNotEmpty) {
      return '验证码发送失败，稍后再试';
    }
    _smsToken = _jsonString(text, 'smsToken');
    if (_smsToken.isEmpty) return '验证码发送失败，稍后再试';
    return null;
  }

  /// 提交验证码。成功返回 null。
  Future<String?> verifySms(String phone, String code) async {
    if (_smsToken.isEmpty) return '请先获取验证码';
    _lastRiskUrl = null;
    _lastLoginBody = '';
    _selectReturnUrl = '';
    final resp = await _post(_loginUrl, {
      ..._commonFields(),
      'loginId': phone,
      'loginId2': '',
      'phoneCode': '86',
      'countryCode': 'CN',
      'smsCode': code,
      'smsToken': _smsToken,
      'keepLogin': 'false',
      'contextToken': '',
    });
    final location = resp.headers['location'] ?? '';
    final text = location.isEmpty ? _text(resp) : await _get(location);
    if (location.isEmpty && !_isRiskPage(text)) {
      final result = _jsonString(text, 'loginResult').toLowerCase();
      final hasError = _jsonString(text, 'hasError').toLowerCase();
      final title = _jsonString(text, 'titleMsg');
      // 布尔值和字符串两种返回格式都存在。拒绝优先于跳转和成功标志。
      if (hasError == 'true' ||
          title.isNotEmpty ||
          const {'fail', 'failed', 'error', 'failure'}.contains(result)) {
        if (title.contains('验证码') &&
            RegExp('错误|不正确|有误|不对|过期|失效').hasMatch(title)) {
          return '验证码错误或已过期，请核对最新短信';
        }
        return '淘宝未通过本次验证，请改用网页登录';
      }
      if (result != 'success' &&
          hasError != 'false' &&
          _jsonString(text, 'redirectUrl').isEmpty &&
          parseAccounts(text).isEmpty &&
          !hasSession) {
        return _unknownResult;
      }
    }
    _lastLoginBody = text;
    return null;
  }

  /// 登录后常见的多账号选择页：解析出账号列表。
  List<CainiaoLoginAccount> parseAccounts(String html) {
    final accounts = <CainiaoLoginAccount>[];
    final seen = <String>{};
    final re = RegExp(r'\{[^{}]*\}');
    for (final m in re.allMatches(html)) {
      final text = m.group(0)!;
      if (!text.contains('"uniqId"')) continue;
      try {
        final map = jsonDecode(text) as Map;
        final id = (map['uniqId'] ?? '').toString().trim();
        if (id.isEmpty || !seen.add(id)) continue;
        accounts.add(CainiaoLoginAccount(
          uniqId: id,
          nick: (map['taobaoNick'] ?? '').toString(),
          avatar: (map['imageUrl'] ?? '').toString(),
          lastActive: (map['lastActiveTime'] ?? '').toString(),
        ));
      } catch (_) {}
    }
    return accounts;
  }

  /// 用选中的账号完成登录。
  ///
  /// [returnUrl] 缺省用多账号页解析出的 `viewData.returnUrl`。
  Future<CainiaoLoginResult> selectAccount(
      String returnUrl, String uniqId) async {
    final base = returnUrl.isNotEmpty ? returnUrl : _selectReturnUrl;
    if (base.isEmpty) {
      return const CainiaoLoginResult.failed('账号选择已过期，请重新登录');
    }
    final uri = _next(base);
    final query = uri.hasQuery && uri.query.isNotEmpty ? '${uri.query}&' : '';
    final url = uri.replace(
        query: '${query}uniqId=${Uri.encodeQueryComponent(uniqId)}');
    return _settle(await _get(url.toString()));
  }

  /// 统一收尾，账号选择和安全验证优先于已收到的部分登录态。
  CainiaoLoginResult _settle(String body) {
    final risk = _lastRiskUrl;
    if (risk != null) return CainiaoLoginResult.riskCheck(risk);
    final iv = RegExp(
      r'''https://passport\.taobao\.com/iv/[^"'\s]+havana_iv_token=[A-Za-z0-9\-_]+''',
    ).firstMatch(body)?.group(0);
    if (iv != null || _isRiskPage(body)) {
      // 不能对短信提交地址发 GET 重放验证。无独立验证地址时改走网页登录。
      if (iv == null && _page.path.endsWith('/login.do')) {
        return const CainiaoLoginResult.failed('淘宝需要重新验证，请改用网页登录');
      }
      _lastRiskUrl = iv == null ? _page.toString() : _next(iv).toString();
      return CainiaoLoginResult.riskCheck(_lastRiskUrl);
    }
    final accounts = parseAccounts(body);
    if (accounts.isNotEmpty) {
      _selectReturnUrl = returnUrlOf(body);
      if (_selectReturnUrl.isEmpty) {
        return const CainiaoLoginResult.failed('账号选择已过期，请重新登录');
      }
      return CainiaoLoginResult.needSelect(accounts);
    }
    if (_page.path.contains('multiAccountSelect')) {
      return const CainiaoLoginResult.failed('没能读取账号列表，请重试');
    }
    if (hasSession) return const CainiaoLoginResult.done();
    return const CainiaoLoginResult.failed('淘宝未返回完整登录信息，请改用网页登录');
  }

  /// 短信和账号选择可能返回同一种跳转，始终由当前淘宝页面解析。
  Future<CainiaoLoginResult> continueAfterVerify(String loginBody) async {
    final body = loginBody.isNotEmpty ? loginBody : _lastLoginBody;
    if (_lastRiskUrl != null ||
        _isRiskPage(body) ||
        body.contains('"uniqId"')) {
      return _settle(body);
    }
    final redirect = _jsonString(body, 'redirectUrl');
    if (redirect.isEmpty) return _settle(body);
    return _settle(await _get(redirect));
  }

  String returnUrlOf(String html) {
    final raw = _jsonString(html, 'returnUrl');
    return raw.isEmpty ? '' : _next(raw).toString();
  }

  void dispose() {
    _http.close();
  }

  static String _jsonString(String text, String key) {
    // 支持纯 JSON 和登录网页中内嵌的 JSON 片段，交给解码器处理转义。
    final m = RegExp('"$key"' r'\s*:\s*("(?:[^"\\]|\\.)*"|true\b|false\b)')
        .firstMatch(text);
    if (m == null) return '';
    try {
      return jsonDecode(m.group(1)!).toString();
    } on FormatException {
      return '';
    }
  }
}
