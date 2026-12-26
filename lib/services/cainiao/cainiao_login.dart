import 'dart:convert';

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

  final Map<String, String> _jar = {};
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

  Future<http.Response> _get(String url, {int maxHops = 0}) async {
    var current = Uri.parse(url);
    var hops = 0;
    while (true) {
      final resp = await _http
          .get(current, headers: {
            'Cookie': _cookieHeader,
            'User-Agent': _loginUa,
          })
          .timeout(const Duration(seconds: 15));
      _absorb(resp);
      final location = resp.headers['location'];
      final next = current.resolve(location ?? '').toString();
      if (_isRiskUrl(current.toString()) || _isRiskUrl(next)) {
        _lastRiskUrl = _isRiskUrl(current.toString())
            ? current.toString()
            : next;
        return resp;
      }
      if (location == null || location.isEmpty || hops >= maxHops) return resp;
      hops++;
      current = current.resolve(location);
    }
  }

  /// 把 WebView 里验证完成后拿到的 cookie 并进本次会话（风控放行后的收尾）。
  void mergeCookies(String cookieHeader) {
    for (final part in cookieHeader.split(';')) {
      final item = part.trim();
      final i = item.indexOf('=');
      if (i <= 0) continue;
      final k = item.substring(0, i).trim();
      final v = item.substring(i + 1).trim();
      if (k.isEmpty) continue;
      if (v.isEmpty || v == 'deleted') {
        _jar.remove(k);
      } else {
        _jar[k] = v;
      }
    }
  }

  /// 当前是否会话完整（cookie2 与 unb 同时存在）。
  bool get hasSession =>
      (_jar['cookie2'] ?? '').isNotEmpty && (_jar['unb'] ?? '').isNotEmpty;

  bool _isRiskUrl(String url) =>
      url.contains('iv/verify_modes') ||
      url.contains('passport.taobao.com/iv/');

  bool _isRiskPage(String body) =>
      body.contains('window.ivModel') || body.contains('list_strategy_tpl');

  // ------------------------------------------------------------- 发送验证码

  /// 打开登录页拿 csrf。
  Future<String?> openLoginPage() async {
    final resp = await _get(_loginPageUrl);
    final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (_isRiskPage(html)) return '风控';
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
        'pageTraceId':
            '215046e1${DateTime.now().millisecondsSinceEpoch}a324ad',
      };

  Future<http.Response> _post(String url, Map<String, String> form) {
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
    return _http
        .send(req)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
  }

  /// 处理 POST 的响应：吸收 cookie；如果是 302 就按 Location 手动跟下去，
  /// 每一跳都经过 _get，cookie 不会丢。返回落地页的响应与正文。
  Future<Map<String, dynamic>> _followAfterPost(
      http.Response resp, Uri base) async {
    _absorb(resp);
    final location = resp.headers['location'] ?? '';
    if (location.isEmpty) {
      return {
        'url': base.toString(),
        'text': utf8.decode(resp.bodyBytes, allowMalformed: true),
      };
    }
    final next = base.resolve(location).toString();
    final landed = await _get(next, maxHops: 5);
    return {
      'url': landed.request?.url.toString() ?? next,
      'text': utf8.decode(landed.bodyBytes, allowMalformed: true),
    };
  }

  /// 发送短信验证码。成功返回 null，失败返回给用户看的中文原因。
  Future<String?> sendSms(String phone) async {
    final openError = await openLoginPage();
    if (openError != null) return openError == '风控' ? '需要安全验证' : openError;
    if (_csrf.isEmpty) return '淘宝登录页打不开，稍后再试';
    final resp = await _post(_sendSmsUrl, {
      ..._commonFields(),
      'phoneCode': '86',
      'loginId': phone,
      'loginId2': '',
      'countryCode': 'CN',
      'codeLength': '4',
    });
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final title = _jsonString(text, 'titleMsg');
    if (title.isNotEmpty) return title;
    final m = RegExp(r'"smsToken"\s*:\s*"([^"]+)"').firstMatch(text);
    _smsToken = m?.group(1) ?? '';
    if (_smsToken.isEmpty) return '验证码发送失败，稍后再试';
    return null;
  }

  /// 提交验证码。成功返回 null。
  Future<String?> verifySms(String phone, String code) async {
    if (_smsToken.isEmpty) return '请先获取验证码';
    _lastRiskUrl = null;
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
    final landed = await _followAfterPost(resp, Uri.parse(_loginUrl));
    final text = landed['text'] as String;
    final landedUrl = landed['url'] as String;
    // 只有没跳走（仍是 JSON 结果）时才按 JSON 判断成败。
    final wasRedirect = (resp.headers['location'] ?? '').isNotEmpty;
    if (!wasRedirect) {
      final title = _jsonString(text, 'titleMsg');
      if (title.isNotEmpty) return title;
      final result = _jsonString(text, 'loginResult');
      final hasError = _jsonString(text, 'hasError');
      if (result != 'success' && hasError != 'false') {
        return '验证码不对，或登录没成功';
      }
    }
    if (_isRiskUrl(landedUrl)) _lastRiskUrl = landedUrl;
    _lastLoginBody = text;
    return null;
  }

  /// 登录后常见的多账号选择页：解析出账号列表。
  List<CainiaoLoginAccount> parseAccounts(String html) {
    final accounts = <CainiaoLoginAccount>[];
    final re = RegExp(r'\{[^{}]*(?:\{[^{}]*\})?[^{}]*\}');
    for (final m in re.allMatches(html)) {
      final text = m.group(0)!;
      if (!text.contains('"uniqId"')) continue;
      try {
        final map = jsonDecode(text) as Map;
        accounts.add(CainiaoLoginAccount(
          uniqId: (map['uniqId'] ?? '').toString(),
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
  Future<CainiaoLoginResult> selectAccount(String returnUrl, String uniqId) async {
    final base = returnUrl.isNotEmpty ? returnUrl : _selectReturnUrl;
    if (base.isEmpty) {
      return const CainiaoLoginResult.failed('账号选择已过期，请重新登录');
    }
    final url = '${base.contains('?') ? '$base&' : '$base?'}uniqId=$uniqId';
    final resp = await _get(url, maxHops: 5);
    return _settle(resp);
  }

  /// 处理一次 GET 的结果：风控页交 WebView，否则看会话是否完整。
  Future<CainiaoLoginResult> _settle(http.Response resp) async {
    final finalUrl = resp.request?.url.toString() ?? '';
    final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (_isRiskUrl(finalUrl)) {
      _lastRiskUrl = finalUrl;
      return CainiaoLoginResult.riskCheck(finalUrl);
    }
    final iv = RegExp(
      r'''https://passport\.taobao\.com/iv/[^"'\s]+havana_iv_token=[A-Za-z0-9\-_]+''',
    ).firstMatch(html)?.group(0);
    if (iv != null) return _followIv(iv);
    if (_isRiskPage(html)) {
      _lastRiskUrl = finalUrl;
      return CainiaoLoginResult.riskCheck(finalUrl);
    }
    return _finish();
  }

  /// 跟随 iv 校验链（login_check.htm?...havana_iv_token=...）：逐跳收 Set-Cookie，
  /// 直到落地完整会话或进入需要人工操作的身份验证页。
  Future<CainiaoLoginResult> _followIv(String ivUrl) async {
    try {
      final resp = await _get(ivUrl, maxHops: 5);
      final finalUrl = resp.request?.url.toString() ?? ivUrl;
      final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (_isRiskUrl(finalUrl) || _isRiskPage(html)) {
        final risk = _lastRiskUrl ??
            (_isRiskUrl(finalUrl) ? finalUrl : ivUrl);
        _lastRiskUrl = risk;
        return CainiaoLoginResult.riskCheck(risk);
      }
      return _finish();
    } catch (_) {
      return const CainiaoLoginResult.failed('登录校验没有完成，请重试');
    }
  }

  CainiaoLoginResult _finish() {
    if (_jar['cookie2'] != null &&
        _jar['cookie2']!.isNotEmpty &&
        _jar['unb'] != null &&
        _jar['unb']!.isNotEmpty) {
      return const CainiaoLoginResult.done();
    }
    return const CainiaoLoginResult.failed('登录没有完成，请重试');
  }

  /// 在 [verifySms] 成功后调用：处理返回的 redirectUrl / returnUrl。
  Future<CainiaoLoginResult> continueAfterVerify(String loginBody) async {
    final body = loginBody.isNotEmpty ? loginBody : _lastLoginBody;
    final redirect = _jsonString(body, 'redirectUrl').replaceAll(r'\/', '/');
    // 情况一：登录响应直接就是多账号选择页（POST 跟着 302 跳过去的）。
    if (redirect.isEmpty) {
      final accounts = parseAccounts(body);
      if (accounts.isNotEmpty) {
        _selectReturnUrl = returnUrlOf(body);
        return CainiaoLoginResult.needSelect(accounts);
      }
    }
    if (redirect.contains('multiAccountSelect')) {
      final resp = await _get(redirect, maxHops: 3);
      final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
      final accounts = parseAccounts(html);
      if (accounts.isEmpty) {
        return const CainiaoLoginResult.failed('没能读取账号列表，请重试');
      }
      _selectReturnUrl = returnUrlOf(html);
      return CainiaoLoginResult.needSelect(accounts);
    }
    if (redirect.isEmpty) {
      // 已经跟着 302 落地了：是风控页就交 WebView，否则看会话是否完整。
      final risk = _lastRiskUrl;
      if (risk != null && _isRiskUrl(risk)) {
        return CainiaoLoginResult.riskCheck(risk);
      }
      if (_isRiskPage(body)) {
        if (risk != null && risk.isNotEmpty) {
          return CainiaoLoginResult.riskCheck(risk);
        }
        return const CainiaoLoginResult.failed('触发了安全验证，请再试一次');
      }
      return _finish();
    }
    final resp = await _get(redirect, maxHops: 5);
    return _settle(resp);
  }

  /// 在首跳 302 进入多账号页时，页面里带的 `returnUrl`。
  String returnUrlOf(String html) {
    return RegExp(r'"returnUrl"\s*:\s*"([^"]+)"')
            .firstMatch(html)
            ?.group(1)
            ?.replaceAll(r'\/', '/') ??
        '';
  }

  void dispose() {
    _http.close();
  }

  static String _jsonString(String text, String key) {
    final m = RegExp('"$key"\\s*:\\s*"([^"]*)"').firstMatch(text);
    return m?.group(1) ?? '';
  }
}
