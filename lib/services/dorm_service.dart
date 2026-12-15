import 'brief_prefs.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'campus/campus_session.dart';
import 'campus/campus_store.dart';
import 'campus/cas_client.dart';
import 'campus/jwgl_client.dart' show CampusException;
import 'campus/web_campus_client.dart' show SessionProbe;
import 'campus/webvpn.dart';
import 'dorm_bridge.dart';
import 'dorm_web_client.dart';
import 'net_mode.dart';
import 'storage_service.dart';
part 'dorm_models.dart';

/// 宿舍电费（2026-10-23）。
///
/// 数据来自校内「慧新E校」平台（`10.3.100.110`，**仅校园网可达**）：
///   CAS 登录换平台 token → 逐层查校区/楼栋 → 按房号查余额。
///
/// 约定：
/// - token 只存内存，不落盘、不打日志；
/// - 失败一律返回 null，由界面决定文案，不弹错误；
/// - 宿舍（楼栋 + 房号）存本机，非敏感信息。
class DormService {
  DormService._();

  static const String base = 'http://10.3.100.110';

  /// 内网会话。校外（[CampusNetMode.webvpn]）时把 URL 改写挂到会话层——
  /// 这样「起始请求 + 每一跳 302」都会被包装，平台换票链才不会断在中间。
  static CampusSession _newSession() => CampusSession(
        urlRewrite:
            NetMode.current == CampusNetMode.webvpn ? WebVpn.wrapUrl : null,
      );

  /// 回归测试用的数据接缝；生产环境始终为 null，不改真实网络与登录流程。
  static Future<CardTurnoverPage?> Function({int page, int size, String type})?
      debugTurnoverFetcher;

  /// 回归测试用：跳过内网可达性探测。
  static Future<void> Function()? debugEnsureNetworkFresh;

  /// 平台注册给 CAS 的 service（从统一认证跳转地址抄下来，必须一字不差）。
  static const String casService =
      'http://10.3.100.110/berserker-auth/cas/login/lyCas'
      '?targetUrl=http%3A%2F%2F10.3.100.110%2Fplat%2F%3Fname%3DloginTransit';

  /// 来源参数：**必须是 app**。实测 `h5` / `pc` 都会被服务端以 4030
  /// 「服务大厅未授权」拒掉（2026-10-26 用真实账号验证）。
  /// 且要**双份携带**：GET 走 query，再另加同名头（官方前端拦截器行为）。
  static const String _synSource = 'app';

  static const String _basic =
      'Basic bW9iaWxlX3NlcnZpY2VfcGxhdGZvcm06bW9iaWxlX3NlcnZpY2VfcGxhdGZvcm1fc2VjcmV0';
  static const String _chargeBasic = 'Basic Y2hhcmdlOmNoYXJnZV9zZWNyZXQ=';

  static String? _token;
  static String? _tokenSno;

  /// 持久会话：CAS 登录态 + **WebVPN 网关 cookie** 都在这里。
  ///
  /// 🔴 校外必须复用同一个会话对象 —— 网关认 `wengine_vpn_ticket…` cookie，
  /// 每次新建空会话都会被当成未登录、直接回登录页 HTML。
  /// （2026-10-26「查询失败」的真因：ensureLogin 用完就把会话关掉了，
  ///   后面每个接口又各自 new 一个空会话，直连靠 token 头能过、走网关全挂。）
  static CampusSession? _session;

  /// 该会话创建时的网络模式。模式切换（直连 ↔ 网关）必须重建 ——
  /// 否则会话里挂的 urlRewrite 还是旧的，请求会发错地方。
  static CampusNetMode? _sessionMode;

  /// CAS 票据（TGT）。有效期远长于 ST，留着可反复换 ST ——
  /// 充值跳转、卡包换票就不必每次重新登录（省 3~5 秒，也少碰风控）。
  static String? _tgt;
  static int _authVersion = 0;

  /// 已登录会话（[ensureLogin] 成功后非空）。
  static CampusSession? get activeSession => _session;

  // ---------------- Web 端（浏览器）会话状态 ----------------
  //
  // 浏览器连不到内网：整条链（CAS → TGT → WebVPN 换票 → 网关 cookie →
  // 平台 ST → 平台票 → oauth token → getThirdData）跑在控制端，客户端只持有一个
  // `session_id`（服务端会话的句柄）。它**不落日志、不进 URL**。
  static String? _webSid;
  static String? _webSidUser;
  static DateTime? _webSidAt;

  /// 待人工回填验证码的会话（服务端三轮自动识别失败时）。
  static String? _webPendingSid;
  static String? _webPendingUser;

  /// Web 端待人工识别的验证码图片（base64）。
  static String? _webCaptchaB64;

  /// 一卡通充值地址缓存（一次 D5 调用同时给出预热地址与充值页地址）。
  static DormCardRechargeUrl? _webCardBundle;

  /// Web 端最近一次拿到的电费充值地址（含网关登录地址）。
  static DormRechargeUrl? _webRechargeBundle;

  static const String _kWebSid = 'dorm_web_sid';
  static const String _kWebSidUser = 'dorm_web_sid_user';
  static const String _kWebSidAt = 'dorm_web_sid_at';

  /// 服务端会话 TTL（12 小时，与控制端一致）。
  static const Duration _webSidTtl = Duration(hours: 12);

  /// Web 端：待人工识别的验证码图片（base64）；为空 = 不需要人工回填。
  static String? get webCaptchaB64 => _webCaptchaB64;

  /// 测试用：读当前 Web 端会话 id。
  @visibleForTesting
  static String? get debugWebSid => _webSid;

  /// 测试接缝：把 Web 分支在普通（dart:io）环境下也打开，用于离线跑契约测试。
  @visibleForTesting
  static bool debugWebPlatform = false;

  /// 当前是不是「浏览器」运行环境。
  static bool get _isWeb => kIsWeb || debugWebPlatform;

  /// 内网可达性（2 秒超时）。不在校园网时用它快速短路，避免弹窗卡住。
  static Future<bool> isAvailable() async {
    if (_isWeb) return DormWebClient.controlReachable();
    final s = _newSession();
    try {
      final r = await s
          .get('$base/berserker-app/frontInfo?synAccessSource=mobile')
          .timeout(const Duration(seconds: 2));
      return r.body.contains('"code":200');
    } catch (_) {
      return false;
    } finally {
      s.close();
    }
  }

  /// 用本机账密换 token（同一学号复用内存结果）。
  /// 最近一次登录失败的具体阶段（空 = 没失败）。
  static String lastLoginError = '';

  /// 测试用：直接注入账密（生产不设置）。供 live 联通测试跑完整业务方法。
  @visibleForTesting
  static String? debugSno;
  @visibleForTesting
  static String? debugPwd;

  /// 测试用：读当前 access_token（只在诊断脚本里用）。
  @visibleForTesting
  static String? get debugToken => _token;

  /// 串行化所有 CAS / WebVPN / 平台票据操作。
  ///
  /// 之前余额刷新和充值预热会各自登录一次，后者换票时可能让前者的 TGT
  /// 失效；表现就是「更新数据时点充值，偶尔打不开充值页」。
  static Future<void> _authGate = Future<void>.value();

  static Future<T> _authLocked<T>(Future<T> Function() action) async {
    final previous = _authGate;
    final gate = Completer<void>();
    _authGate = gate.future;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
    }
  }

  static Future<String?> loginOrError() {
    if (_isWeb) return _authLocked(_webLoginRun);
    return _authLocked(() => _login());
  }

  // ---------------- Web 端登录（会话在控制端） ----------------

  /// Web 端登录：整条内网链在控制端跑，客户端只拿一个 `session_id`。
  ///
  /// 返回 null = 登录成功；非 null = 失败原因（中文）。
  static Future<String?> _webLoginRun() async {
    final generation = _authVersion;
    lastLoginError = '';
    String sno;
    String pwd;
    if (debugSno != null) {
      sno = debugSno!.trim();
      pwd = debugPwd ?? '';
    } else {
      final cfg = await StorageService.loadUserConfig();
      sno = cfg.username.trim();
      pwd = cfg.password;
    }
    if (_authVersion != generation) return '登录状态已变化';
    if (sno.isEmpty || pwd.isEmpty) {
      lastLoginError = sno.isEmpty ? '请先登录' : '请在「我的」重新登录后使用此服务';
      return lastLoginError;
    }

    // 已有可用会话就复用（同账号新登录会踢掉旧会话，别乱踢）。
    final sid = _webSid;
    if (sid != null && sid.isNotEmpty && _webSidUser == sno) {
      final probe = await DormWebClient.ping(sid);
      if (_authVersion != generation || _webSid != sid) return '登录状态已变化';
      if (probe == SessionProbe.alive) return null;
      if (probe == SessionProbe.unreachable) {
        // 控制端不可达：会话状态未知，**不要**作废（否则断网就等于掉登录）。
        lastLoginError = '服务暂不可用，请稍后重试';
        return lastLoginError;
      }
      _webSid = null;
    }

    try {
      // mode=bridge：只做 CAS 登录拿 TGT —— 服务端出口 IP 被 WebVPN 网关 403，
      // 内网这最后一段只能由浏览器经网关去读（见 `dorm_bridge.dart`）。
      cancelWebCaptcha();
      final start = await DormWebClient.startSession(sno, pwd, mode: 'bridge');
      if (_authVersion != generation) {
        unawaited(DormWebClient.logout(start.sessionId));
        return '登录状态已变化';
      }
      if (!start.loggedIn) {
        // 服务端自动识别验证码失败 → 需要人工回填。
        _webPendingSid = start.sessionId;
        _webPendingUser = sno;
        _webCaptchaB64 = start.captchaB64;
        lastLoginError = '登录失败(验证码)';
        return lastLoginError;
      }
      _webPendingSid = null;
      _webPendingUser = null;
      _webCaptchaB64 = null;
      _webSid = start.sessionId;
      _webSidUser = sno;
      _webSidAt = DateTime.now();
      await _persistWebSid();
      return null;
    } on CampusException catch (e) {
      lastLoginError = e.message;
      return lastLoginError;
    } catch (_) {
      lastLoginError = '登录失败(网络)';
      return lastLoginError;
    }
  }

  static void cancelWebCaptcha() {
    final sid = _webPendingSid;
    _webPendingSid = null;
    _webPendingUser = null;
    _webCaptchaB64 = null;
    if (sid != null) unawaited(DormWebClient.logout(sid));
  }

  /// Web 端：回填人工识别的验证码（服务端三轮自动识别失败时用）。
  ///
  /// 成功返回 null；失败返回中文原因。
  static Future<String?> submitWebCaptcha(String code) async {
    final sid = _webPendingSid;
    final user = _webPendingUser;
    if (sid == null || sid.isEmpty) {
      lastLoginError = '登录失败(验证码)';
      return lastLoginError;
    }
    try {
      await DormWebClient.submitCaptcha(sid, code.trim());
      if (sid != _webPendingSid) return '登录状态已变化';
      _webPendingSid = null;
      _webPendingUser = null;
      _webCaptchaB64 = null;
      _webSid = sid;
      _webSidUser = user;
      _webSidAt = DateTime.now();
      await _persistWebSid();
      lastLoginError = '';
      return null;
    } on CampusException catch (e) {
      lastLoginError = e.message;
      return lastLoginError;
    } catch (_) {
      lastLoginError = '登录失败(验证码)';
      return lastLoginError;
    }
  }

  /// Web 端：确保有可用的服务端会话，返回 `session_id`（不可用返回 null）。
  ///
  /// ⚠️ 关键修正：旧实现只看本地 12h TTL，TTL 未到就直接拿旧 sid 去查 ——
  /// 而服务端会话可能早已失效（控制端重启、会话被挤掉），于是查询必然失败并
  /// 提示「登录状态不在」。现在改成**每次都探活**：
  /// - alive → 直接用；
  /// - expired → 先试免验证码续期（服务端用 TGT / 平台凭据重铸），仍不行才重登；
  /// - unreachable → 保留 sid，提示「服务暂不可用，请稍后重试」（不是掉登录）。
  static Future<String?> _webSessionId() async {
    if (!_isWeb) return null;
    final generation = _authVersion;
    final owner = (debugSno ?? (await StorageService.loadUserConfig()).username).trim();
    if (generation != _authVersion || owner.isEmpty) {
      lastLoginError = '请先登录';
      return null;
    }
    await _restoreWebSid(owner);
    if (generation != _authVersion) return null;
    if (_webSid != null && _webSidUser != owner) {
      lastLoginError = '账号已变化，请重新登录';
      return null;
    }
    var sid = _webSid;
    if (sid != null && sid.isNotEmpty) {
      final probe = await DormWebClient.ping(sid);
      if (generation != _authVersion || _webSid != sid) return null;
      if (probe == SessionProbe.alive) {
        _webSidAt = DateTime.now();
        await _persistWebSid();
        return sid;
      }
      if (probe == SessionProbe.unreachable) {
        lastLoginError = '服务暂不可用，请稍后重试';
        return null;
      }
      // expired：先试静默续期（免验证码）。
      final refreshed = await DormWebClient.refresh(sid);
      if (generation != _authVersion || _webSid != sid) return null;
      if (refreshed == SessionProbe.alive) {
        _webSidAt = DateTime.now();
        await _persistWebSid();
        return sid;
      }
      if (refreshed == SessionProbe.unreachable) {
        lastLoginError = '服务暂不可用，请稍后重试';
        return null;
      }
      _webSid = null;
      sid = null;
    }
    final err = await loginOrError();
    if (err != null || generation != _authVersion || _webSidUser != owner) return null;
    return _webSid;
  }

  static Future<void> _persistWebSid() async {
    try {
      final p = await SharedPreferences.getInstance();
      final sid = _webSid;
      if (sid == null || sid.isEmpty) {
        await Future.wait([p.remove(_kWebSid), p.remove(_kWebSidUser), p.remove(_kWebSidAt)]);
        return;
      }
      await Future.wait([
        p.setString(_kWebSid, sid),
        p.setString(_kWebSidUser, _webSidUser ?? ''),
        p.setInt(_kWebSidAt, _webSidAt?.millisecondsSinceEpoch ?? 0),
      ]);
    } catch (_) {
      // 存储失败不影响本次会话使用（内存里还有）。
    }
  }

  static Future<void> _restoreWebSid(String owner) async {
    final generation = _authVersion;
    if (_webSid != null) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (generation != _authVersion || p.getString(_kWebSidUser) != owner) return;
      final sid = p.getString(_kWebSid);
      final at = p.getInt(_kWebSidAt) ?? 0;
      if (sid == null || sid.isEmpty || at <= 0) return;
      if (DateTime.now().millisecondsSinceEpoch - at >= _webSidTtl.inMilliseconds) {
        return;
      }
      _webSid = sid;
      _webSidUser = p.getString(_kWebSidUser);
      _webSidAt = DateTime.fromMillisecondsSinceEpoch(at);
    } catch (_) {
      // 读不到就算了，下次重新登录。
    }
  }

  static Future<String?> _login({bool force = false}) {
    final version = _authVersion;
    return _loginRun(version, NetMode.current, force).timeout(
      const Duration(seconds: 40),
      onTimeout: () {
        if (_authVersion == version) _authVersion++;
        return lastLoginError = '登录失败(超时)';
      },
    );
  }

  static Future<String?> _loginRun(
      int version, CampusNetMode mode, bool force) async {
    lastLoginError = '';
    // 测试注入时完全绕过本机存储（flutter_secure_storage 在测试环境无平台通道）
    String sno;
    String pwd;
    if (debugSno != null) {
      sno = debugSno!.trim();
      pwd = debugPwd ?? '';
    } else {
      final cfg = await StorageService.loadUserConfig();
      sno = cfg.username.trim();
      pwd = cfg.password;
    }
    if (sno.isEmpty || pwd.isEmpty) {
      lastLoginError = '登录失败(缺账密)';
      return lastLoginError;
    }
    if (_authVersion != version || mode != NetMode.current) return '登录状态已变化';
    if (!force &&
        _token != null &&
        _tokenSno == sno &&
        _session != null &&
        _sessionMode == NetMode.current) {
      return null;
    }

    CampusSession? s;
    try {
      s = _newSession();
      final login = await CasClient.login(s, sno, pwd, service: casService);
      if (!login.ok || login.tgt == null) {
        lastLoginError = switch (login.status) {
          CasClient.badCredential => '登录失败(密码)',
          CasClient.captchaFailed => '登录失败(验证码)',
          CasClient.throttled => '登录过于频繁，请稍后再试',
          _ => '登录失败(账号)',
        };
        return lastLoginError;
      }

      // 🔴 校外必须先登录 WebVPN 网关，再走平台换票。
      //
      // 位置很关键：平台的登录链（lyCas → 302 /plat/?ticket=…）**全在内网**，
      // 没有网关登录态就到不了、平台票也就拿不到。而 CAS 换 ST 时传的 service
      // 必须保持**原始内网地址**（CAS 会校验与平台注册值一致），包装交给
      // CampusSession.urlRewrite 逐跳完成 —— 所以这里只补网关登录这一步。
      if (NetMode.current == CampusNetMode.webvpn) {
        final vpnErr = await WebVpn.login(s, login.tgt!);
        if (vpnErr != null) {
          lastLoginError = '登录失败($vpnErr)';
          return lastLoginError;
        }
      }

      final stResp = await s.postForm(
        '${CasClient.casBase}/lyuapServer/v1/tickets/${login.tgt}',
        {'service': casService},
        headers: {'Referer': '${CasClient.casBase}/'},
      );
      final st = stResp.body.trim();
      if (!st.startsWith('ST-')) {
        lastLoginError = '登录失败(票据)';
        return lastLoginError;
      }

      // 🔴 关键：CAS 的 ST 不能直接换 token。
      // 必须先访问 lyCas?ticket=ST，平台会 302 到 /plat/?ticket=<平台自己的票>，
      // 拿这张「转换后的票」去 oauth 才能换到 access_token（已实测）。
      // 🔴 平台票只出现在**中间那一跳**的 URL 上，必须逐跳捕获。
      //
      // 直连时 `/plat/?ticket=` 直接 200，最终 URL 里还有票，所以「只看最终 URL」
      // 碰巧能用；走 WebVPN 时网关会多跳一次、最终落点是门户首页，票就丢了 ——
      // 于是退回用 ST 换 token，拿到的是低权限 token，一卡通报
      // 「4030 服务大厅未授权1」（2026-10-26 实测）。
      var platformTicket = '';
      try {
        platformTicket = await locatePlatformTicket(
          s,
          "$casService&ticket=${Uri.encodeComponent(st)}",
        );
      } catch (_) {
        // 拿不到就退回用 ST 试一次
      }
      final ticketForToken =
          platformTicket.isEmpty ? st : platformTicket;

      final tokenResp = await s.postForm(
        '$base/berserker-auth/oauth/token',
        {
          'username': ticketForToken,
          'password': ticketForToken,
          'grant_type': 'password',
          'scope': 'all',
          'loginFrom': 'app',
          'logintype': 'sso',
          'device_token': 'h5',
        },
        headers: {'Authorization': _basic},
      );
      final j = CampusSession.tryJson(tokenResp.body);
      final token = j?['access_token']?.toString();
      if (token == null || token.isEmpty) {
        lastLoginError = '登录失败(换取)';
        return lastLoginError;
      }

      // 超时、退出账号或切网后，旧请求不能再覆盖当前会话。
      if (_authVersion != version || mode != NetMode.current) return '登录状态已变化';
      _token = token;
      _tokenSno = sno;
      _tgt = login.tgt;
      _authVersion++;
      // 保留会话：WebVPN 的登录 cookie 就存在这里，后续所有内网请求必须复用它
      _session?.close();
      _session = s;
      _sessionMode = mode;
      s = null; // 已由 _session 持有，别让 finally 关掉
      return null;
    } catch (_) {
      if (lastLoginError.isEmpty) lastLoginError = '登录失败(网络)';
      return lastLoginError;
    } finally {
      s?.close();
    }
  }

  static void clearToken() {
    if (_isWeb) {
      _authVersion++;
      _balanceRequest = null;
      DormBridge.cancelActive();
      // Web 端会话在服务端：本地 token 一律清掉，并**释放服务端会话**。
      final sid = _webSid;
      _webSid = null;
      _webSidUser = null;
      _webSidAt = null;
      final pending = _webPendingSid;
      if (pending != null) unawaited(DormWebClient.logout(pending));
      _webPendingSid = null;
      _webPendingUser = null;
      _webCaptchaB64 = null;
      _webCardBundle = null;
      _webRechargeBundle = null;
      _webTurnoverCache = null;
      _webTurnoverAt = null;
      _persistWebSid();
      if (sid != null && sid.isNotEmpty) {
        // 尽力而为：注销失败不影响本地清理。
        DormWebClient.logout(sid);
      }
      return;
    }
    _token = null;
    _tokenSno = null;
    _tgt = null;
    _authVersion++;
    _session?.close();
    _session = null;
    _sessionMode = null;
  }

  /// 预置楼栋：即使不在校园网，弹窗也能选。
  /// （完整列表在首次联网成功后缓存到本机，之后离线也能用。）
  static const List<DormBuilding> _seed = [
    DormBuilding(feeitemid: 448, value: 'A5&李园壹號A5', name: '李一', available: true),
    DormBuilding(feeitemid: 448, value: 'A7&李园贰號A7', name: '李二', available: true),
    DormBuilding(feeitemid: 448, value: 'A6&李园叄号A6', name: '李三', available: true),
    DormBuilding(feeitemid: 448, value: 'A8&李园肆号A8', name: '李四', available: true),
    DormBuilding(feeitemid: 448, value: 'A9&李园伍号A9', name: '李五', available: true),
    DormBuilding(feeitemid: 448, value: 'A10&李园陆号A10', name: '李六', available: true),
    DormBuilding(feeitemid: 448, value: 'A11&李园柒号A11', name: '李七', available: true),
    DormBuilding(feeitemid: 448, value: 'A12&李园捌号A12', name: '李八', available: true),
    DormBuilding(feeitemid: 449, value: '12460&李九', name: '李九', campus: '1&无锡学院', available: true),
    DormBuilding(feeitemid: 449, value: '13276&李十', name: '李十', campus: '1&无锡学院', available: true),
    DormBuilding(feeitemid: 449, value: '12868&李十一', name: '李十一', campus: '1&无锡学院', available: true),
    DormBuilding(feeitemid: 448, value: 'A1&桃园壹號A1', name: '桃一', available: true),
    DormBuilding(feeitemid: 448, value: 'A2&桃园贰號A2', name: '桃二', available: true),
    DormBuilding(feeitemid: 448, value: 'A3&桃园叁號A3', name: '桃三', available: true),
    DormBuilding(feeitemid: 448, value: 'A4&桃园肆號A4', name: '桃四', available: true),
    DormBuilding(feeitemid: 450, value: '2309046091500776&1号楼', name: '梅一', campus: '2309045673200002&无锡学院'),
    DormBuilding(feeitemid: 450, value: '2407124814801010&2号楼', name: '梅二', campus: '2309045673200002&无锡学院'),
    DormBuilding(feeitemid: 450, value: '2407124814300001&3号楼', name: '梅三', campus: '2309045673200002&无锡学院'),
    DormBuilding(feeitemid: 448, value: 'A9L&青教公寓A9L', name: '青教公寓', available: true),
  ];

  /// 楼栋列表：直接返回预置（不缓存、不联网、不随平台变化）。
  static Future<List<DormBuilding>> buildings() async => _seed;

  /// Web 端查电费：**浏览器经网关桥接**去读内网，客户端只负责解析。
  ///
  /// 为什么不能走控制端代跑：WebVPN 网关按**出口 IP** 拦截 —— 服务器出口
  /// （上海电信 IDC）访问网关一律 403，用户浏览器却正常。所以内网这一段换成
  /// 用户浏览器自己读（见 `dorm_bridge.dart` 的完整说明）。
  ///
  /// 解析口径与安卓端**完全一致**（同一个 [parseMoney] / [parseKwh] /
  /// [parseUnitPrice] / [defaultUnitPrice]），所以两端结果一模一样。
  static Future<ElectricityInfo?> _webQuery(DormInfo dorm) async {
    Map<String, dynamic> map;
    try {
      map = await DormBridge.query(
        session: _webSessionForBridge,
        feeitemid: dorm.feeitemid,
        campus: dorm.campus,
        building: dorm.buildingValue,
        room: dorm.room,
      );
    } on CampusException catch (e) {
      lastLoginError = e.message;
      if (e.needRelogin) {
        // 会话真过期：清 sid，下次查询会静默续期 / 重登。
        _webSid = null;
        await _persistWebSid();
      }
      return null;
    } catch (_) {
      lastLoginError = '服务暂不可用，请稍后重试';
      return null;
    }

    final show = (map['showData'] as Map?)?.cast<String, dynamic>() ?? const {};
    final text = (show['信息'] ?? '').toString();
    final data = (map['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final balance = parseMoney(text);
    var kwh = parseKwh(text);
    if (kwh == null && balance != null) {
      // 449/450 不下发电量 → 按单价换算（文案自带单价优先，否则用学校电价）
      final price = parseUnitPrice(text) ?? defaultUnitPrice;
      if (price > 0) kwh = balance / price;
    }
    return ElectricityInfo(
      text: text,
      balance: balance,
      kwh: kwh,
      buildingName: (data['buildingName'] ?? dorm.buildingName).toString(),
      room: (data['room'] ?? dorm.room).toString(),
    );
  }

  static Future<ElectricityInfo?> query(DormInfo dorm) async {
    if (_isWeb) return _webQuery(dorm);
    final loginErr = await loginOrError();
    if (loginErr != null) {
      lastLoginError = loginErr; // 绑定本次，避免被并发调用清空
      return null;
    }
    final map = await _post(dorm.feeitemid, 'IEC', 3, {
      'campus': dorm.campus,
      'building': dorm.buildingValue,
      'room': dorm.room,
    });
    if (map == null) return null;

    final show = (map['showData'] as Map?)?.cast<String, dynamic>() ?? const {};
    final text = (show['信息'] ?? '').toString();
    final data = (map['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final balance = parseMoney(text);
    var kwh = parseKwh(text);
    if (kwh == null && balance != null) {
      // 449/450 不下发电量 → 按单价换算（文案自带单价优先，否则用学校电价）
      final price = parseUnitPrice(text) ?? defaultUnitPrice;
      if (price > 0) kwh = balance / price;
    }
    return ElectricityInfo(
      text: text,
      balance: balance,
      kwh: kwh,
      buildingName: (data['buildingName'] ?? dorm.buildingName).toString(),
      room: (data['room'] ?? dorm.room).toString(),
    );
  }

  /// 一卡通余额（内网平台）。
  ///
  /// 返回失败原因，便于界面区分：
  ///   `登录失败`  CAS 换 token 没成功
  ///   `无卡账号`  平台用户信息里找不到卡账号
  ///   `查询失败`  接口返回异常 / 没有卡
  ///
  /// Web 端一卡通余额：走融合门户（门户 cookie 罐由服务端持有）。
  ///
  /// 控制端没有 `card-balance` 端点，所以复用融合门户那条已验证的链路：
  /// [LocalCampusService.fetchCardBalance] 在 Web 端会用代理会话去访问门户，
  /// 门户 cookie 由服务端维护，浏览器这边不需要任何 Cookie。
  static Future<CardQueryResult>? _balanceRequest;
  static Future<CardQueryResult> _webCardBalance() {
    final generation = _authVersion;
    return _balanceRequest ??= _readWebBalance(generation).whenComplete(() {
      if (generation == _authVersion) _balanceRequest = null;
    });
  }

  static Future<CardQueryResult> _readWebBalance(int generation) async {
    String sno;
    String pwd;
    if (debugSno != null) {
      sno = debugSno!.trim();
      pwd = debugPwd ?? '';
    } else {
      final cfg = await StorageService.loadUserConfig();
      sno = cfg.username.trim();
      pwd = cfg.password;
    }
    if (sno.isEmpty) {
      return const CardQueryResult(reason: '登录失败(缺账密)');
    }
    // 服务端刚登录完那会儿门户罐里可能还没有卡片配置，第一次一定失败；
    // 等一会儿再试一次就能拿到（实测刷新一次就好）。
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        if (generation != _authVersion) return const CardQueryResult(reason: '登录状态已变化');
        final data = await LocalCampusService.fetchCardBalance(sno, pwd);
        if (generation != _authVersion) return const CardQueryResult(reason: '登录状态已变化');
        final raw = data['balance'];
        final balance =
            raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
        if (balance == null || !balance.isFinite) {
          return const CardQueryResult(reason: '查询失败');
        }
        return CardQueryResult(balance: balance);
      } on CampusException catch (e) {
        final retryable = e.message.contains('未在门户找到');
        if (retryable && attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 1500));
          continue;
        }
        return CardQueryResult(reason: e.message);
      } catch (_) {
        return const CardQueryResult(reason: '暂不可用');
      }
    }
    return const CardQueryResult(reason: '暂不可用');
  }

  static Future<CardQueryResult> fetchCardBalanceDetailed() async {
    if (_isWeb) return _webCardBalance();
    final loginErr = await loginOrError();
    if (loginErr != null) return CardQueryResult(reason: loginErr);
    final s = _session;
    if (s == null) return const CardQueryResult(reason: '查询失败');
    try {
      final headers = {
        'synjones-auth': 'bearer $_token',
        'synAccessSource': _synSource,
      };

      // ① 用户信息里找卡账号（字段名各版本不同，递归找 key 含 account/card 的）
      final ur = await s.get(
        '$base/berserker-base/user?synAccessSource=$_synSource',
        headers: headers,
      );
      final uj = CampusSession.tryJson(ur.body);
      if (uj == null) {
        // 不是 JSON → 多半被网关/登录页拦了，**不能报「无卡账号」**
        // （那两个字的误导性极强，2026-10-26 排查时就是被它带偏的）
        if (s == _session && ur.body.trimLeft().startsWith('<')) clearToken();
        return const CardQueryResult(reason: '查询失败');
      }
      final account = _findAccount(uj);
      if (account == null) {
        // 区分「平台报错」和「确实没有卡号」：前者多半是 token 不对
        // （VPN 下换了会话/票据），后者才是真没卡。混在一起会误导排查。
        final code = uj['code']?.toString();
        if (code != null && code != '200') {
          final msg = (uj['msg'] ?? uj['message'] ?? uj['message'] ?? '')
              .toString();
          return CardQueryResult(
              reason: '查询失败($code${msg.isEmpty ? '' : ' $msg'})');
        }
        return const CardQueryResult(reason: '无卡账号');
      }

      // ② 查卡
      final r = await s.get(
        '$base/berserker-app/ykt/tsm/queryCard'
        '?account=$account&synAccessSource=$_synSource',
        headers: headers,
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null || j['code']?.toString() != '200') {
        return const CardQueryResult(reason: '查询失败');
      }
      final d = (j['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      final cards = (d['card'] as List<dynamic>?) ?? const [];
      if (cards.isEmpty) return const CardQueryResult(reason: '查询失败');
      final first = (cards.first as Map).cast<String, dynamic>();
      final acc = (first['accinfo'] as List<dynamic>?) ?? const [];
      for (final a in acc) {
        if (a is Map && a['balance'] is num) {
          return CardQueryResult(
              balance: (a['balance'] as num).toDouble() / 100);
        }
      }
      final elec = first['elec_accamt'];
      if (elec is num) {
        return CardQueryResult(balance: elec.toDouble() / 100);
      }
      return const CardQueryResult(reason: '查询失败');
    } catch (_) {
      return const CardQueryResult(reason: '查询失败');
    } finally {
      // 持久会话**不能关**：WebVPN cookie 在里面，一关下一次请求就是空会话
    }
  }

  /// 从 302 的 Location 里取 `ticket` 参数（平台票是二次编码的，解一次）。
  /// 逐跳跟随 302 链，找出**平台票**（非 `ST-` 前缀的 `?ticket=`）。
  ///
  /// 为什么不能只看最终 URL：平台票只出现在中间那一跳（`/plat/?ticket=…`）。
  /// 直连时那一跳直接 200 所以碰巧能取到；走 WebVPN 时网关会多跳一次，
  /// 最终落点已是门户首页，票就丢了 —— 退回用 ST 换 token 会得到低权限 token，
  /// 一卡通报「4030 服务大厅未授权1」（2026-10-26 实测）。
  ///
  /// 抽成公开静态方法是为了能用本地桩服务器测（不依赖真实账号）。
  static Future<String> locatePlatformTicket(
    CampusSession s,
    String startUrl, {
    int maxHops = 6,
  }) async {
    var hopUrl = startUrl;
    for (var i = 0; i < maxHops; i++) {
      final res = await s.get(hopUrl, followRedirects: false);
      var tk = _ticketParam(hopUrl);
      if (tk.isEmpty) tk = _ticketParam(res.url);
      if (tk.isNotEmpty && !tk.startsWith('ST-')) return tk;

      final loc = res.location;
      if (loc == null || loc.isEmpty) break;
      hopUrl = CampusSession.nextHop(hopUrl, loc);

      final tk2 = _ticketParam(hopUrl);
      if (tk2.isNotEmpty && !tk2.startsWith('ST-')) return tk2;
    }
    return '';
  }

  static String _ticketParam(String location) {
    if (location.isEmpty) return '';
    final uri = Uri.tryParse(location);
    final raw = uri?.queryParameters['ticket'] ?? '';
    if (raw.isEmpty) return '';
    return Uri.decodeComponent(raw);
  }

  /// 找「卡账号」：优先 cardAccount（实测 4630），再 cardId / cardNo，
  /// 最后才退回 account（那是学号，不能用于查卡）。
  static String? _findAccount(dynamic node) {
    final found = <String, String>{};
    void walk(dynamic n) {
      if (n is Map) {
        n.forEach((k, v) {
          final key = k.toString().toLowerCase();
          if (v is String || v is num) {
            found[key] = v.toString();
          } else {
            walk(v);
          }
        });
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    // 🔴 2026-11-04 审查 P2：候选表里原来有 `'account'`，与上面注释
    //    「account 是学号，不能用于查卡」直接矛盾。判据 `^\d{3,10}$` 对
    //    8-12 位学号完全成立，一旦接口没返回 cardAccount/cardId/cardNo，
    //    就会拿学号去查卡：轻则平台返回空 card（用户看到"查询失败"而实际
    //    是"无卡账号"），重则平台按学号返回另一张卡（教师卡/临时卡）的
    //    余额。这条链路最终通向充值入口，不能留兜底。
    for (final k in const [
      'cardaccount',
      'cardid',
      'yktaccount',
      'cardno',
    ]) {
      final v = found[k] ?? '';
      if (v.isNotEmpty && RegExp(r'^\d{3,10}$').hasMatch(v)) return v;
    }
    return null;
  }

  // ---------------- 持久化缓存（进页面先显示，再覆盖） ----------------

  static const String _kCardCache = 'card_balance_cache_v2';
  static const String _kElecCache = 'elec_balance_cache_v1';

  static String _currentOwner(SharedPreferences prefs) =>
      (debugSno ?? prefs.getString('user_username') ?? '').trim();

  static Future<double?> loadCardCache() async {
    final p = await SharedPreferences.getInstance();
    if (_isWeb) {
      final owner = _currentOwner(p);
      if (owner.isEmpty || p.getString('web_card_owner') != owner) return null;
    }
    final v = p.getDouble(_isWeb ? _kCardCache : StorageService.scopedKey(p, _kCardCache));
    return v;
  }

  static Future<void> saveCardCache(double v) async {
    final p = await SharedPreferences.getInstance();
    if (_isWeb) {
      final owner = _currentOwner(p);
      if (owner.isEmpty) return;
      await Future.wait([
        p.setDouble(_kCardCache, v),
        p.setString('web_card_owner', owner),
          BriefPrefs.balanceSaved(p),
      ]);
      return;
    }
    final generation = StorageService.accountRevision.value;
    await p.setDouble(StorageService.scopedKey(p, _kCardCache), v);
    if (generation != StorageService.accountRevision.value) return;
    // 同步到旧缓存键，桌面小组件读的是这份。
    await BriefPrefs.balanceSaved(p);
    await StorageService.saveCardBalanceCache(v);
  }

  /// 缓存按「楼栋 + 房号」区分：换宿舍后旧数据自动失效。
  static String elecCacheKey(DormInfo d) =>
      '${d.buildingValue}|${d.room}';

  static Future<ElectricityInfo?> loadElecCache(DormInfo dorm) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(StorageService.scopedKey(p, _kElecCache));
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      // 兼容旧格式（没有 key）：楼栋名 + 房号对得上就认
      if (m['key'] != null && m['key'] != elecCacheKey(dorm)) return null;
      if (m['key'] == null) {
        final sameBuilding = (m['building'] ?? '') == dorm.buildingName;
        final sameRoom = (m['room'] ?? '') == dorm.room;
        if (!sameBuilding || !sameRoom) return null;
      }
      return ElectricityInfo(
        text: (m['text'] ?? '').toString(),
        balance: (m['balance'] as num?)?.toDouble(),
        kwh: (m['kwh'] as num?)?.toDouble(),
        buildingName: (m['building'] ?? '').toString(),
        room: (m['room'] ?? '').toString(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveElecCache(
      ElectricityInfo i, DormInfo dorm) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      StorageService.scopedKey(p, _kElecCache),
      jsonEncode({
        'key': elecCacheKey(dorm),
        'ts': DateTime.now().millisecondsSinceEpoch,
        'text': i.text,
        'balance': i.balance,
        'kwh': i.kwh,
        'building': i.buildingName,
        'room': i.room,
      }),
    );
  }


  // ---------------- 消费流水（2026-10-24 实测） ----------------

  /// 一卡通消费流水。返回 null = 失败。
  ///
  /// `type`: 空=全部 / 1=收入 / 2=支出。
  static Future<CardTurnoverPage?> fetchTurnover({
    int page = 1,
    int size = 20,
    String type = '',
    bool forceRefresh = false,
  }) async {
    final debugFetcher = debugTurnoverFetcher;
    if (debugFetcher != null) {
      return debugFetcher(page: page, size: size, type: type);
    }
    if (_isWeb) {
      // Web 端：流水走浏览器桥（平台接口在网关 origin 内同源可读，
      // 服务端出口 IP 被网关 403，只能由用户浏览器去拿）。
      // 第一页且刚查过：直接回缓存（来回切详情页时不再开窗）。
      final cached = _webTurnoverCache;
      // 手动核对扣款时必须重新查询，不能把旧流水当作刚更新的结果。
      if (!forceRefresh && page == 1 && type.isEmpty &&
          cached != null && _webFresh(_webTurnoverAt)) {
        final owner = _currentOwner(await SharedPreferences.getInstance());
        if (owner.isNotEmpty && owner == _webSidUser) return cached;
        lastLoginError = '账号已变化，请重新登录';
        return null;
      }
      try {
        final payload = await DormBridge.turnover(
          session: _webSessionForBridge,
          renewSession: _renewBridgeSession,
          page: page,
          size: size,
          type: type,
        );
        if (payload['records'] is! List ||
            (payload['current'] != null && int.tryParse('${payload['current']}') != page)) {
          throw CampusException('学校返回的流水不完整，请重试');
        }
        final parsed = _parseTurnoverPage(payload, page);
        if (parsed.items.isEmpty && parsed.total > 0 && page <= parsed.pages) {
          throw CampusException('本页流水未返回，请重试');
        }
        lastLoginError = '';
        if (page == 1 && type.isEmpty) {
          _webTurnoverCache = parsed;
          _webTurnoverAt = DateTime.now();
        }
        return parsed;
      } on CampusException catch (e) {
        lastLoginError = e.message;
        return null;
      } catch (_) {
        lastLoginError = '交易明细查询失败，请重试';
        return null;
      }
    }
    var result = await _fetchTurnoverOnce(page: page, size: size, type: type);
    // 平台 token 过期时请求会清 token 并返回 null；自动重登一次，
    // 避免详情页偶发「进入后一片空白，要手动更新」。
    if (result == null && _token == null) {
      result = await _fetchTurnoverOnce(page: page, size: size, type: type);
    }
    return result;
  }

  /// 把平台流水回执（`{records,total,current,pages}`）解析成页面模型。
  ///
  /// 安卓直连与 Web 桥接共用这一份口径：`tranamt`/`cardBalance` 单位是**分**，
  /// `typeFrom == '1'` 是收入。
  static CardTurnoverPage _parseTurnoverPage(
    Map<String, dynamic> d,
    int page,
  ) {
    final records = (d['records'] as List<dynamic>?) ?? const [];
    final list = <CardTxn>[];
    for (final item in records) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final fen = int.tryParse('${m['tranamt'] ?? ''}') ?? 0;
      final bal = int.tryParse('${m['cardBalance'] ?? ''}');
      final income = '${m['typeFrom'] ?? ''}' == '1';
      list.add(CardTxn(
        time: '${m['jndatetimeStr'] ?? ''}',
        title: '${m['payName'] ?? m['resume'] ?? ''}',
        place: '${m['locationName'] ?? ''}',
        amountYuan: fen / 100,
        isIncome: income,
        balanceYuan: bal == null ? null : bal / 100,
      ));
    }
    return CardTurnoverPage(
      items: list,
      total: int.tryParse('${d['total'] ?? 0}') ?? 0,
      current: int.tryParse('${d['current'] ?? page}') ?? page,
      pages: int.tryParse('${d['pages'] ?? 1}') ?? 1,
    );
  }

  static Future<CardTurnoverPage?> _fetchTurnoverOnce({
    int page = 1,
    int size = 20,
    String type = '',
  }) async {
    if (await loginOrError() != null) return null;
    final s = _session;
    if (s == null) return null;
    try {
      // 🔴 分页参数名是 `current`，不是 `pageNum`（2026-11-06 实测）。
      //    传 pageNum / pageNo / currentPage 服务端一律忽略、恒回第 1 页
      //    （响应里 current 也恒为 1），于是「查看更多」每点一次就把同样的
      //    前 10 条再追加一遍 —— 用户看到的就是「交易明细重复前十条」。
      //    传 current=2 才真的换页（current=2、首条时间前移）。
      final r = await s.get(
        '$base/berserker-search/search/personal/turnover'
        '?type=$type&current=$page&pageSize=$size'
        '&synAccessSource=$_synSource',
        headers: {
          'synjones-auth': 'bearer $_token',
          'synAccessSource': _synSource,
        },
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null) {
        // 回来不是 JSON = 多半被网关弹回登录页。清掉登录态，下次调用会静默重登；
        // 否则 token 还在、永远走同一个死会话（表现为一直「查询失败」）。
        if (s == _session && r.body.trimLeft().startsWith('<')) clearToken();
        return null;
      }
      if (j['code']?.toString() != '200') return null;
      final d = (j['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      return _parseTurnoverPage(d, page);
    } catch (_) {
      return null;
    } finally {
      // 持久会话**不能关**：WebVPN cookie 在里面，一关下一次请求就是空会话
    }
  }

  /// 网关域的 cookie（供内置 WebView 注入，免去在页面里再登录一次）。
  ///
  /// 🔴 只挑网关自己的 cookie：平台侧 cookie（会话/票据）不往外给，
  /// WebView 只该拿到"已登录网关"这一个事实。
  static Map<String, String> get vpnCookies {
    final all = _session?.cookies ?? const <String, String>{};
    return {
      for (final e in all.entries)
        if (e.key.startsWith('wengine_vpn_ticket') ||
            e.key.startsWith('show_') ||
            e.key == 'heartbeat')
          e.key: e.value,
    };
  }

  /// Web 端电费充值：一次拿到「网关登录地址 + 充值页地址」。
  ///
  /// 浏览器要**先**开网关登录地址（拿到自己的网关票据 cookie），**再**开充值页
  /// （自带 token，打开即登录）。非 Web 端返回 null。
  static Future<DormRechargeUrl?> webRechargeFor(int feeitemid) async {
    if (!_isWeb) return null;
    final sid = await _webSessionId();
    if (sid == null) {
      if (lastLoginError.isEmpty) lastLoginError = '暂不可用';
      return null;
    }
    try {
      final bundle = await DormWebClient.rechargeUrl(sid, feeitemid);
      _webRechargeBundle = bundle;
      return bundle;
    } on CampusException catch (e) {
      lastLoginError = e.message;
      if (e.needRelogin) _webSid = null;
      return null;
    } catch (_) {
      lastLoginError = '暂不可用';
      return null;
    }
  }

  /// Web 端最近一次拿到的充值地址（含网关登录地址）。
  static DormRechargeUrl? get webRechargeBundle => _webRechargeBundle;

  /// Web 端最近一次拿到的**一卡通**充值地址（含网关登录地址）。
  ///
  /// 浏览器要在**网关 origin** 下先登一次（用自己的 ST），才能打开预热地址
  /// 和充值页 —— 所以三段地址都要用：网关登录 → 预热 → 充值页。
  static DormCardRechargeUrl? get webCardBundle => _webCardBundle;

  /// Web 端流水「刚查过」的标记。
  ///
  /// 网页版每次真正查询都要把浏览器窗口开到网关去，**代价高**（还会打断用户）。
  /// 所以查过之后 10 分钟内直接沿用结果：进出服务页、来回切详情页都不再开窗，
  /// 用户点「手动更新」才强制重查。
  static const Duration _webCacheTtl = Duration(minutes: 10);
  static CardTurnoverPage? _webTurnoverCache;
  static DateTime? _webTurnoverAt;

  static bool _webFresh(DateTime? at) =>
      at != null && DateTime.now().difference(at) < _webCacheTtl;

  /// 取 Web 会话 id，拿不到就按「上次错误」抛出去（供桥接层复用）。
  static Future<String> _webSessionForBridge() async {
    final sid = await _webSessionId();
    if (sid == null || sid.isEmpty) {
      throw CampusException(lastLoginError.isEmpty ? '暂不可用' : lastLoginError);
    }
    return sid;
  }

  static Future<String> _renewBridgeSession(String rejected) async {
    final generation = _authVersion;
    if (_webSid != rejected) throw CampusException('登录状态已变化');
    final state = await DormWebClient.refresh(rejected);
    if (generation != _authVersion || _webSid != rejected) {
      throw CampusException('登录状态已变化');
    }
    if (state == SessionProbe.alive) return rejected;
    if (state == SessionProbe.unreachable) throw CampusException('网络异常，请稍后重试');
    _webSid = null;
    await _persistWebSid();
    if (generation != _authVersion) throw CampusException('登录状态已变化');
    return _webSessionForBridge();
  }

  /// 取 Web 会话 id（云打印跳转等外部调用方用；拿不到就抛上次错误）。
  static Future<String> webSessionId() => _webSessionForBridge();

  /// Web 端**电费充值**：桥页现拼充值页地址，并在同一个命名窗口里打开。
  ///
  /// 为什么地址不能由服务端给：充值页 URL 要带平台 `access_token`，而平台只有
  /// 浏览器进得去（服务端出口 IP 被网关 403）。返回 null = 成功。
  ///
  /// ⚠️ 内部第一条语句是同步开窗，所以调用方**必须**在用户手势里直接调用它
  /// （前面不能有 await），否则会被浏览器弹窗拦截。
  static Future<String?> openWebElecRecharge(int feeitemid) =>
      DormBridge.openRecharge(
        session: _webSessionForBridge,
        feeitemid: feeitemid,
      );

  /// Web 端**一卡通充值**：同上，桥页额外给一个预热地址，先预热再进充值页。
  static Future<String?> openWebCardRecharge() => DormBridge.openRecharge(
        session: _webSessionForBridge,
        renewSession: _renewBridgeSession,
        card: true,
      );

  static const cardBagUrl = '$base/campus-card/cardRecharge'
      '?appId=27&loginFrom=h5&synAccessSource=h5';

  // WebVpn.wrapUrl 只检查主机，不检查当前网络。直连时不能误走未登录的网关。
  static String _rechargeUrl(String url) =>
      NetMode.current == CampusNetMode.webvpn ? WebVpn.wrapUrl(url) : url;

  static String? cardBagRechargeUrl() {
    if (_isWeb) return _webCardBundle?.url;
    return NetMode.current == CampusNetMode.offline ? null : _rechargeUrl(cardBagUrl);
  }

  static Future<String?> rechargeUrlFor(int feeitemid, {bool force = false}) async {
    if (_isWeb) return (await webRechargeFor(feeitemid))?.url;
    if (NetMode.current == CampusNetMode.offline) return null;
    if (await _authLocked(() => _login(force: force)) != null) return null;
    final token = _token;
    if (token == null || _sessionMode != NetMode.current) return null;
    final pay = Uri.encodeComponent('$base/plat');
    return _rechargeUrl(
      '$base/charge-app?name=pays&id=$feeitemid&paymentUrl=$pay'
      '&token=${Uri.encodeComponent(token)}',
    );
  }

  /// 用已登录的同一网关会话另取一张一次性平台票，不能复用换过 OAuth 的票。
  static Future<String?> _cardTicket(CampusSession s, String tgt) async {
    try {
      final r = await s.postForm(
        '${CasClient.casBase}/lyuapServer/v1/tickets/$tgt',
        {'service': casService},
        headers: {'Referer': '${CasClient.casBase}/'},
      );
      final st = r.body.trim();
      if (!st.startsWith('ST-')) return null;
      final ticket = await locatePlatformTicket(
        s,
        '$casService&ticket=${Uri.encodeComponent(st)}',
      );
      return ticket.isEmpty ? null : ticket;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> cardBagLoginUrl({bool force = false}) async {
    if (_isWeb) {
      // Web 端由控制端 D5 一并给出「预热地址 + 充值页地址」，这里把预热地址缓存好，
      // 随后 [cardBagRechargeUrl] 就能直接取到充值页地址。
      final sid = await _webSessionId();
      if (sid == null) {
        if (lastLoginError.isEmpty) lastLoginError = '暂不可用';
        return null;
      }
      try {
        final bundle = await DormWebClient.cardRechargeUrl(sid);
        _webCardBundle = bundle;
        return bundle.warmupUrl.isEmpty ? null : bundle.warmupUrl;
      } on CampusException catch (e) {
        lastLoginError = e.message;
        if (e.needRelogin) _webSid = null;
        return null;
      } catch (_) {
        lastLoginError = '暂不可用';
        return null;
      }
    }
    return _authLocked(() async {
      // 如果 TGT 或网关过期，刷新整个会话一次，避免用旧 cookie 打开新票。
      for (var attempt = 0; attempt < 2; attempt++) {
        if (NetMode.current == CampusNetMode.offline) return null;
        if (await _login(force: force || attempt > 0) != null) return null;
        final s = _session;
        final tgt = _tgt;
        if (s == null || tgt == null) return null;
        final ticket = await _cardTicket(s, tgt);
        if (s != _session || _sessionMode != NetMode.current) return null;
        if (ticket == null) continue;
        return _rechargeUrl(
          '$base/plat/?name=loginTransit&ticket=${Uri.encodeComponent(ticket)}'
          '&targetUrl=${Uri.encodeComponent(cardBagUrl)}',
        );
      }
      return null;
    });
  }

  // ---------------- 消费流水缓存 ----------------

  static const String _kTxnCache = 'card_txn_cache_v1';

  static Future<CardTurnoverPage?> loadTurnoverCache() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(StorageService.scopedKey(p, _kTxnCache));
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (_isWeb && (_currentOwner(p).isEmpty || m['owner'] != _currentOwner(p))) {
        return null;
      }
      final list = (m['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => CardTxn(
                time: '${e['t'] ?? ''}',
                title: '${e['n'] ?? ''}',
                place: '${e['p'] ?? ''}',
                amountYuan: (e['a'] as num?)?.toDouble() ?? 0,
                isIncome: e['i'] == true,
                balanceYuan: (e['b'] as num?)?.toDouble(),
              ))
          .toList();
      if (list.isEmpty) return null;
      return CardTurnoverPage(
        items: list,
        total: (m['total'] as num?)?.toInt() ?? list.length,
        current: (m['current'] as num?)?.toInt() ?? 1,
        pages: (m['pages'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveTurnoverCache(CardTurnoverPage page) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      StorageService.scopedKey(p, _kTxnCache),
      jsonEncode({
        if (_isWeb) 'owner': _currentOwner(p),
        'items': [
          for (final t in page.items)
            {
              't': t.time,
              'n': t.title,
              'p': t.place,
              'a': t.amountYuan,
              'i': t.isIncome,
              'b': t.balanceYuan,
            }
        ],
        'total': page.total,
        'current': page.current,
        'pages': page.pages,
      }),
    );
  }



  /// 电费/一卡通快捷充值（原生建单，四步）。
  ///
  /// 返回：`ok` / `needPassword` / 其他错误文案。
  /// - `tranamt` 单位是**元**（服务端口径，不乘 100）
  /// - 建单前补齐 `third_party`（电费房间上下文）
  /// - 免密判据只有 `nopassword == 1`；否则删单并回落官方充值
  static Future<String> quickRecharge({
    required int feeitemid,
    required double yuan,
    DormInfo? dorm,
  }) async {
    final loginErr = await loginOrError();
    if (loginErr != null) return loginErr;
    final s = _session;
    if (s == null) return '登录失败';
    try {
      final h = {
        'Authorization': _chargeBasic,
        'synjones-auth': 'bearer $_token',
        'synAccessSource': _synSource,
      };

      // 电费：带上房间上下文（末级 IEC 的 map.data）
      String? thirdParty;
      if (dorm != null) {
        final raw = await _roomData(s, dorm, h);
        if (raw != null && raw.isNotEmpty) {
          thirdParty = jsonEncode(raw);
        }
      }

      // ① 建单（tranamt 单位：元）
      final orderBody = <String, String>{
        'feeitemid': '$feeitemid',
        'tranamt': yuan.toStringAsFixed(2),
        'flag': 'choose',
        'source': 'app',
        'paystep': '0',
      };
      if (thirdParty != null) orderBody['third_party'] = thirdParty;

      final r1 = await s.postForm('$base/blade-pay/pay', orderBody, headers: h);
      final j1 = CampusSession.tryJson(r1.body);
      final d1 = (j1?['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      final orderid = (d1['orderid'] ?? '').toString();
      if (orderid.isEmpty) {
        return (j1?['msg'] ?? '建单失败').toString();
      }
      if ((d1['orderflag'] ?? '').toString() == 'results') return 'ok';

      // ② 支付方式
      final r2 = await s.get(
        '$base/charge/pay/getpayinfo?orderid=$orderid',
        headers: h,
      );
      final j2 = CampusSession.tryJson(r2.body);
      final payList = (j2?['payList'] as List<dynamic>?) ?? const [];
      if (payList.isEmpty) {
        await _dropOrder(s, orderid, h);
        return 'needPassword';
      }
      final p0 = (payList.first as Map).cast<String, dynamic>();
      final noPwd = p0['nopassword'] == 1 || p0['nopassword'] == true;
      final paytype = '${p0['code'] ?? ''}';
      final paytypeid = '${p0['payid'] ?? ''}';

      // ③ 查账户：必须**不带** ccctype，否则会被当成提交
      final r3 = await s.postForm(
        '$base/blade-pay/pay',
        {
          'orderid': orderid,
          'paystep': '2',
          'paytype': paytype,
          'paytypeid': paytypeid,
        },
        headers: h,
      );
      final j3 = CampusSession.tryJson(r3.body);
      final d3 = (j3?['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      final accountno = (d3['accountno'] ?? '').toString();
      final ccctype = (d3['ccctype'] ?? '').toString();

      if (!noPwd) {
        await _dropOrder(s, orderid, h);
        return 'needPassword';
      }

      // ④ 提交（带 accountno + ccctype）
      final r4 = await s.postForm(
        '$base/blade-pay/pay',
        {
          'orderid': orderid,
          'paystep': '2',
          'paytype': paytype,
          'paytypeid': paytypeid,
          'accountno': accountno,
          'ccctype': ccctype,
          'isWX': '0',
        },
        headers: h,
      );
      final j4 = CampusSession.tryJson(r4.body);
      if (j4?['code']?.toString() != '200') {
        return (j4?['msg'] ?? '提交失败').toString();
      }

      // ⑤ 轮询结果（最多 5 次）
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final r5 = await s.get(
          '$base/charge/pay/getpayinfo?orderid=$orderid',
          headers: h,
        );
        final j5 = CampusSession.tryJson(r5.body);
        final order = (j5?['order'] as Map?)?.cast<String, dynamic>() ?? const {};
        if ('${order['status'] ?? ''}' == '1') return 'ok';
      }
      return '订单处理中，请稍后在消费记录确认';
    } catch (_) {
      return '网络异常';
    } finally {
      // 持久会话**不能关**：WebVPN cookie 在里面，一关下一次请求就是空会话
    }
  }

  /// 取某宿舍末级 IEC 的 `map.data`（电费建单的 third_party）。
  static Future<Map<String, dynamic>?> _roomData(
    CampusSession s,
    DormInfo dorm,
    Map<String, String> headers,
  ) async {
    try {
      final r = await s.postForm(
        '$base/charge/feeitem/getThirdData',
        {
          'feeitemid': '${dorm.feeitemid}',
          'type': 'IEC',
          'level': '3',
          'campus': dorm.campus,
          'building': dorm.buildingValue,
          'room': dorm.room,
        },
        headers: headers,
      );
      final j = CampusSession.tryJson(r.body);
      return (j?['map']?['data'] as Map?)?.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  /// 取消未支付订单（必须 JSON body，否则服务端 500）。
  static Future<void> _dropOrder(
    CampusSession s,
    String orderid,
    Map<String, String> headers,
  ) async {
    try {
      await s.postJson(
        '$base/charge/order/deleteOrder',
        {'orderid': orderid},
        headers: headers,
      );
    } catch (_) {
      // 清理失败不影响主流程
    }
  }


  // ---------------- 电费趋势快照 ----------------

  static final electricityRevision = ValueNotifier<int>(0);
  static const String _kElecPoints = 'elec_points_v1';

  /// 记录一次电费余额（按宿舍隔离，各保留最近 60 条）。
  ///
  /// [kwh] 一并存下来，详情页切到「度」时才能按度显示与算差值。
  static Future<void> saveElecPoint(double balance,
      {double? kwh, DormInfo? dorm}) async {
    final key = dorm == null ? '' : elecCacheKey(dorm);
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(StorageService.scopedKey(p, _kElecPoints));
    final list = <Map<String, dynamic>>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        list.addAll(
            (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>());
      } catch (_) {}
    }
    final now = DateTime.now();
    // 同一宿舍 30 分钟内重复查询只更新最后一条，避免刷出一堆点
    for (var i = list.length - 1; i >= 0; i--) {
      if ((list[i]['k'] as String?) == key) {
        final t =
            DateTime.fromMillisecondsSinceEpoch((list[i]['t'] as num).toInt());
        // 充值前的低点必须保留，预测时才能识别余额上升的分界。
        final previous = list[i]['b'];
        if (previous is num && balance <= previous &&
            now.difference(t) < const Duration(minutes: 30)) {
          list.removeAt(i);
        }
        break;
      }
    }
    list.add({
      't': now.millisecondsSinceEpoch,
      'b': balance,
      if (kwh != null) 'e': kwh,
      'k': key,
    });
    if (list.length > 60) list.removeRange(0, list.length - 60);
    if (await p.setString(StorageService.scopedKey(p, _kElecPoints), jsonEncode(list))) {
      electricityRevision.value++;
    }
  }

  static Future<List<({DateTime time, double balance, double? kwh})>>
      loadElecPoints({DormInfo? dorm}) async {
    final key = dorm == null ? '' : elecCacheKey(dorm);
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(StorageService.scopedKey(p, _kElecPoints));
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map>()
          .where((e) => (e['k'] as String?) == key)
          .map((e) => (
                time: DateTime.fromMillisecondsSinceEpoch(
                    (e['t'] as num).toInt()),
                balance: (e['b'] as num).toDouble(),
                kwh: (e['e'] as num?)?.toDouble(),
              ))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// 解析平台文案里的**金额**。
  ///
  /// 三个片区的文案格式**各不相同**（平台自己就没统一，2026-10-26 实测）：
  ///   448 `当前余额517.05元,当前剩余电量957.50度`
  ///   449 `房间当前剩余电费625.35`（无「元」字、无电量）
  ///   450 `房间号：211,剩余金额：29.79，单价：0.5400`
  /// 且余额可能为**负**（`当前余额-12.19元`，欠费）。
  ///
  /// 口径：关键词 + 可选分隔符 + 数字（允许负号），**不做位置解构**——
  /// 不能"取文本里第一个数字"，平台改文案时会错报成房间号或单价。
  @visibleForTesting
  static double? parseMoney(String text) {
    if (text.isEmpty) return null;
    for (final k in const ['剩余金额', '剩余电费', '余额']) {
      final m = RegExp('$k' r'\s*[:：=＝为是]?\s*(-?\d+(?:\.\d+)?)')
          .firstMatch(text);
      if (m != null) return double.tryParse(m.group(1)!);
    }
    return null;
  }

  /// 学校居民电价（元/度）。450 的文案自带单价（实测 0.5400），
  /// 449 不提供 —— 用它换算；两片区实测一致。
  static const double defaultUnitPrice = 0.54;

  /// 解析文案里的单价（450 形如 `单价：0.5400`）。
  @visibleForTesting
  static double? parseUnitPrice(String text) {
    if (text.isEmpty) return null;
    final m = RegExp(r'单价\s*[:：=＝]?\s*(-?\d+(?:\.\d+)?)').firstMatch(text);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  /// 解析剩余电量（只有 448 片区下发，其余返回 null）。
  @visibleForTesting
  static double? parseKwh(String text) {
    if (text.isEmpty) return null;
    final m = RegExp(r'剩余电量\s*[:：=＝为是]?\s*(-?\d+(?:\.\d+)?)')
        .firstMatch(text);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  static Future<Map<String, dynamic>?> _post(
    int feeitemid,
    String type,
    int level,
    Map<String, String> extra,
  ) async {
    final s = _session;
    if (s == null) return null;
    try {
      final r = await s.postForm(
        '$base/charge/feeitem/getThirdData',
        {
          'feeitemid': '$feeitemid',
          'type': type,
          'level': '$level',
          ...extra,
        },
        headers: {
          'Authorization': _chargeBasic,
          'synjones-auth': 'bearer $_token',
        },
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null || j['code']?.toString() != '200') return null;
      return (j['map'] as Map?)?.cast<String, dynamic>();
    } catch (_) {
      return null;
    } finally {
      // 持久会话**不能关**：WebVPN cookie 在里面，一关下一次请求就是空会话
    }
  }
}
