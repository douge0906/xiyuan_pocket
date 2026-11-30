import 'dart:convert';

import 'captcha_solver.dart';
import 'campus_session.dart';

/// 无锡学院统一身份认证（CAS）客户端 —— 纯 Dart，客户端直连。
///
/// 流程（与学校前端一致）：
///   1. GET  /lyuapServer/kaptcha        取验证码图片 + uid
///   2. 本地识别验证码（CaptchaSolver）
///   3. POST /lyuapServer/v1/tickets     提交（密码经 RSA 无填充加密）→ 得 TGT
///   4. TGT 换 ST → 访问 service 建立子系统会话（如教务 JSESSIONID）
///
/// 密码**不落盘、不出设备**（除学校 CAS 外不发往任何第三方）。
class CasClient {
  static const String casBase = 'https://wxcas.cwxu.edu.cn';
  static const String jwglBase = 'https://jwgl.cwxu.edu.cn';
  static const String jwglService = '$jwglBase/sso/lyiotlogin';
  /// 融合门户（一卡通余额等在门户侧）
  static const String portalBase = 'https://my.cwxu.edu.cn';
  static const String portalService = '$portalBase/shiro-cas';

  /// CAS RSA 公钥（从学校前端 bundle 提取；硬编码，不动态获取 → 不存在被替换的风险）
  static const String rsaModulusHex =
      '00b5eeb166e069920e80bebd1fea4829d3d1f3216f2aabe79b6c47a3c18dcee5'
      'fd22c2e7ac519cab59198ece036dcf289ea8201e2a0b9ded307f8fb704136eaeb'
      '670286f5ad44e691005ba9ea5af04ada5367cd724b5a26fdb5120cc95b6431604'
      'bd219c6b7d83a6f8f24b43918ea988a76f93c333aa5a20991493d4eb1117e7b1';
  static const int rsaExponent = 65537;

  /// RSA「无填充」加密（与 CAS 前端 P() 函数一致）：
  /// 把密码按字节小端拼成整数 m，算出 m^e mod n，转 16 进制字符串。
  /// Dart 内置 BigInt.modPow 足够，**不需要 pointycastle 等第三方库**。
  static String rawRsaEncrypt(String password) {
    final n = BigInt.parse(rsaModulusHex, radix: 16);
    final e = BigInt.from(rsaExponent);
    final b256 = BigInt.from(256);
    var m = BigInt.zero;
    var base = BigInt.one;
    for (final code in password.codeUnits) {
      m += BigInt.from(code) * base;
      base *= b256;
    }
    return m.modPow(e, n).toRadixString(16);
  }

  /// 登录结果
  static const String ok = 'ok';
  static const String badCredential = 'bad_credential';
  static const String captchaFailed = 'captcha_failed';
  /// 账号被临时锁定 / 尝试次数过多（不能重试，重试只会延长锁定）
  static const String locked = 'locked';

  /// 本地节流拦下的（8 秒内同账号重复登录）。**不是网络错误** ——
  /// 归到 [networkError] 会让调用方无法区分「等几秒再来」和「网断了」，
  /// `dorm_service` 还会把它说成「登录失败(账号)」。
  static const String throttled = 'throttled';
  static const String networkError = 'network_error';

  /// CAS 登录并拿到 TGT。返回 (状态, TGT 或 null, 说明)。
  ///
  /// [maxAttempts] 次内未登录成功即放弃；验证码识别失败会自动换一张重试。
  // 同一账号 8 秒内只允许发起一次 CAS 登录：自动同步/登录预取会并发调用，
  // 连续提交会被学校按「登录失败次数」计数，最终把账号锁掉。
  static String _throttleUser = '';
  static DateTime _throttleAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// 距离该账号节流窗口结束还差多久；不受节流返回 null。
  ///
  /// 单独抽出来是为了让 [login] 里那段「等一次」的逻辑读起来只有一件事：
  /// 差多久 → 等一下 → 重来。8 秒这个常量本身不动（学校按登录失败次数计锁号，
  /// 放宽它等于把账号往锁上推）。
  static Duration? _throttleRemaining(String username, DateTime now) {
    if (username != _throttleUser) return null;
    const window = Duration(seconds: 8);
    final elapsed = now.difference(_throttleAt);
    if (elapsed >= window) return null;
    return window - elapsed;
  }

  static Future<CasLoginResult> login(
    CampusSession session,
    String username,
    String password, {
    String service = jwglService,
    int maxAttempts = 3,
  }) async {
    var startedAt = DateTime.now();
    final wait = _throttleRemaining(username, startedAt);
    if (wait != null) {
      // 首登会在几秒内并发发起三次 CAS 登录（登录校验 / 一卡通预取 / 电费预取），
      // 后两次必然撞上节流窗口。**等窗口过去再试一次**，而不是直接把
      // 「登录操作过于频繁」抛给用户 —— 否则新用户首登必然看到电费与一卡通
      // 双双「暂不可用」，而且要等下次冷启动才可能好转。
      //
      // 只等一次：等完仍被别的调用抢先占窗口就老实返回 throttled，
      // 不无限排队（那比直接失败更糟）。
      if (wait > const Duration(seconds: 8)) {
        return const CasLoginResult(
            throttled, null, '登录操作过于频繁，请等几秒再试');
      }
      await Future<void>.delayed(wait + const Duration(milliseconds: 150));
      startedAt = DateTime.now();
    }
    _throttleUser = username;
    _throttleAt = startedAt;
    final encrypted = rawRsaEncrypt(password);
    var lastNote = '';

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      // 1) 取验证码
      Map<String, dynamic>? cap;
      try {
        final r = await session.get('$casBase/lyuapServer/kaptcha', headers: {
          'Referer': '$casBase/lyuapServer/login',
          'Origin': casBase,
        });
        cap = CampusSession.tryJson(r.body);
      } catch (e) {
        return CasLoginResult(networkError, null, '取验证码失败：$e');
      }
      if (cap == null) {
        lastNote = '验证码这一步没走通';
        continue;
      }

      final uid = (cap['uid'] ?? '').toString();
      final content = (cap['content'] ?? '').toString();
      final b64 =
          content.contains(',') ? content.split(',').last : content;

      // 2) 本地识别
      String? answer;
      try {
        answer = CaptchaSolver.solve(base64Decode(b64));
      } catch (_) {
        answer = null;
      }
      if (answer == null || answer.isEmpty) {
        lastNote = '验证码识别失败，换一张重试';
        continue;
      }

      // 3) 提交登录
      Map<String, dynamic>? j;
      try {
        final r = await session.postForm(
          '$casBase/lyuapServer/v1/tickets',
          {
            'username': username,
            'password': encrypted,
            'service': service,
            'loginType': '',
            'id': uid,
            'code': answer,
            'otpcode': '',
          },
          headers: {
            'Referer': '$casBase/lyuapServer/login',
            'Origin': casBase,
          },
        );
        j = CampusSession.tryJson(r.body);
      } catch (e) {
        lastNote = '提交登录失败：$e';
        continue;
      }
      if (j == null) {
        lastNote = '登录页面没有返回预期的内容';
        continue;
      }

      final tgt = j['tgt'];
      if (tgt is String && tgt.isNotEmpty) {
        return CasLoginResult(ok, tgt, '登录成功（第 ${attempt + 1} 次尝试）');
      }

      final data = j['data'];
      final code = data is Map ? (data['code'] ?? '').toString() : '';
      final msg = data is Map
          ? '${data['msg'] ?? data['message'] ?? ''}'
          : '';
      if (code == 'PASSERROR') {
        return const CasLoginResult(badCredential, null, '学号或密码不正确');
      }
      // 账号锁定 / 尝试次数过多：立即停止，不再换验证码重试
      if (_looksLocked(code, msg)) {
        return const CasLoginResult(locked, null,
            '账号已被临时锁定，请等 10-15 分钟，或前往统一认证页面登录');
      }
      // CODEFALSE / 其他 → 换验证码重试
      lastNote = code.isEmpty ? '登录未返回票据（$code）' : '验证码错误，重试';
    }
    return CasLoginResult(captchaFailed, null,
        lastNote.isEmpty ? '多次尝试未成功，请稍后重试' : lastNote);
  }

  /// 用 TGT 换 ST 并访问 service，建立子系统会话（cookie 落在 [session] 里）。
  static Future<bool> ssoTo(
    CampusSession session,
    String tgt, {
    String service = jwglService,
  }) async {
    final rSt = await session.postForm(
      '$casBase/lyuapServer/v1/tickets/$tgt',
      {'service': service},
      headers: {'Referer': '$casBase/'},
    );
    var st = rSt.body.trim();
    final j = CampusSession.tryJson(st);
    if (j != null && j['ticket'] is String) st = j['ticket'] as String;
    if (st.isEmpty) return false;

    // service 本身可能带 query（WebVPN 的 `login?cas_login=true`），
    // 此时必须用 `&` 追加，否则会拼出两个 `?`、ticket 丢失。
    final sep = service.contains('?') ? '&' : '?';
    final landing = await session.get(
      '$service${sep}ticket=${Uri.encodeComponent(st)}',
      headers: {'Referer': '$casBase/'},
    );
    // 🔴 必须校验 SSO 落地页，此前这里直接 `return true`。
    // 后果链：教务 302 回登录页 / 500 时 `_sendRaw` 仍正常收尾（url 里带 login），
    // 但 `_doLogin` 会把这套**没登录成功的 cookie** 存进 secure storage；
    // 之后任何业务页都抛 needRelogin → 重登 → 又走这一段 → 又假成功。
    // 用户看到的是「登录成功，但功能区永远说过期，重登也没用」，且没有恢复路径。
    if (!landing.ok || landing.looksLikeLogin) return false;
    return true;
  }

  /// 是否属于「锁定 / 尝试次数过多」的返回。
  static bool _looksLocked(String code, String msg) {
    final s = '${code.toLowerCase()} ${msg.toLowerCase()}';
    return s.contains('lock') ||
        msg.contains('锁定') ||
        msg.contains('次数过多') ||
        msg.contains('尝试次数') ||
        msg.contains('频繁');
  }

  /// 一步到位：登录 + 建立子系统会话。
  static Future<CasLoginResult> loginAndSso(
    CampusSession session,
    String username,
    String password, {
    String service = jwglService,
    int maxAttempts = 3,
  }) async {
    final res = await login(session, username, password,
        service: service, maxAttempts: maxAttempts);
    if (res.status != ok) return res;
    try {
      final ok2 = await ssoTo(session, res.tgt!, service: service);
      if (!ok2) return const CasLoginResult(networkError, null, '换取子系统票据失败');
    } catch (e) {
      return CasLoginResult(networkError, null, '建立会话失败：$e');
    }
    return res;
  }
}

class CasLoginResult {
  final String status; // ok / bad_credential / captcha_failed / network_error
  final String? tgt;
  final String note;

  const CasLoginResult(this.status, this.tgt, this.note);

  bool get ok => status == CasClient.ok;
}
