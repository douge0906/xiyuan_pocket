import 'dart:async';
import 'dart:convert' show Utf8Decoder, base64Decode;
import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../net_mode.dart';
import '../storage_service.dart';
import 'campus_session.dart';
import 'cas_client.dart';
import 'cas_session_center.dart';
import 'cprint_models.dart';
import 'cprint_session_store.dart';
import 'jwgl_client.dart' show CampusException;
import 'webvpn.dart';

/// 云打印扫描件的授权阶段。
enum CprintAuthStage {
  /// 有可用会话，可以请求接口了。
  ok,

  /// 本机没存密码（用户关了「记住密码」），需要让用户输一次。
  needPassword,

  /// 账号或密码错误。
  badCredential,

  /// 账号被 CAS 临时锁定，重试只会延长锁定时间。
  locked,

  /// 校外但 WebVPN 网关没打通（或没登录）。
  webvpnDown,

  /// 既不在校园网、网关也不通。
  offline,

  /// 其它失败（网络异常、SSO 链某一步断了）。
  failed,
}

/// 授权结果。`message` 都是**已经写好的中文**，界面直接显示，不要二次加工。
class CprintAuthResult {
  final CprintAuthStage stage;
  final String message;
  final String? trueName;

  const CprintAuthResult(this.stage, this.message, {this.trueName});

  bool get ok => stage == CprintAuthStage.ok;

  static const CprintAuthResult unknown =
      CprintAuthResult(CprintAuthStage.failed, '云打印授权失败，请稍后重试');
}

/// 无锡学院图书馆「云打印」扫描件客户端。
///
/// ## 它解决什么问题
///
/// 打印机旁那台机器扫出来的文件，存在图书馆的云打印系统里，同学只能回宿舍打开
/// 电脑上网页看。网页版在校外还得先登 WebVPN，路径长、在手机上很难用。
/// 这里把整条链搬进 App：**一次授权，之后直接看列表、下载、分享**。
///
/// ## 链路（2026-11-25 用真实账号逐步实测）
///
/// ```
/// ① GET  zzwy:9130/api/client/Auth/SSoPage?backurl=<scanDoc.html>
///         → 返回 authcenter 地址（里面带 targetPageUrl=base64(落地页)）
/// ② GET  kjyy.cwxu.edu.cn/authcenter/toLoginPage?…
///         → 302，Location 里带 service=https://kjyy…/authcenter/doAuth/<32hex>
/// ③ CAS 登录拿 TGT（走 CasSessionCenter，复用已有 TGT 就不登）
/// ④ POST wxcas/lyuapServer/v1/tickets/<TGT> form{service} → ST-…
/// ⑤ GET  …/doAuth/<32hex>?ticket=ST-…
///         → 302 → SSOLogin?uniToken=… → 302 → UniEntry?SessionId=…&Func=…
///         → 302 → 落地页，**这一跳下发 OSESSIONID**
/// ⑥ GET  zzwy:9130/api/client/Auth/Check → code:0 才算真的登录上
/// ```
///
/// ## 三个必须记住的坑
///
/// 1. **`OSESSIONID` 才是凭据**，`SESSIONID` 只是 SSO 过程中的临时 ID。只带
///    后者一定 `code:4`。
/// 2. **`SSoPage` 单独请求也会下发 `OSESSIONID`，但那时是未登录态**。所以
///    「拿到 cookie」≠「登录成功」，必须靠 ⑥ 的 `code` 判。
/// 3. **校外时网关会把 302 里的内网地址改写成包装 URL**，所以逐跳跟随时不能
///    再自己包一次（会变成 `http-9130/http-9130/…`）。这件事由
///    [WebVpn.wrapUrl] 的幂等性保证 —— 它认不出已包装的地址，就不会重复包。
class CprintClient {
  CprintClient._();

  /// 云打印站点（图书馆内网，只有 http:9130；443 不通）。
  static const String host = 'http://zzwy.cwxu.edu.cn:9130';

  /// 外部浏览器从学校的客户端目录进入。上传回调保持独立。
  static Uri webHome(CampusNetMode mode) {
    const home = '$host/client/';
    return Uri.parse(mode == CampusNetMode.webvpn ? WebVpn.wrapUrl(home) : home);
  }

  /// 网页版的落地页，`backurl` 要的就是它。
  static const String backUrl = '$host/client/new/cprintPc/scanDoc.html';

  /// 上传成功后站点要把浏览器送回这个页面，并把结果拼在
  /// `?code=&fee=&message=` 上。
  ///
  /// 🔴 必须是**绝对地址**。站点自己用的是 `window.location.href` 换掉最后
  /// 一段（`cp_cprint.js` 的 `gourl`），也就是 printDoc.html。我们原来传相对
  /// 路径 `result.html`，服务端拼不出完整回跳地址，直接回
  /// `500 {"Message":"An error has occurred."}` —— 但**任务其实已经进队列了**，
  /// 于是用户看到「上传失败」，再传一次就多一份（2026-11-26 实测）。
  static const String uploadBackUrl = '$host/api/client/new/cprintPc/printDoc.html';

  static const String _api = '$host/api/client';

  /// 持久会话：**校外时 WebVPN 网关 cookie 也在这里面**，所以不能每次请求都新建。
  /// 这与 [DormService] 踩过的坑是同一个：新建空会话 = 网关认为你没登录。
  static CampusSession? _session;

  /// [_session] 是在哪种网络模式下建的（`direct` / `webvpn`）。
  ///
  /// 会话的 `urlRewrite` 在创建那一刻就定死了：校内建的会话没有改写函数，
  /// 出校门后继续用它去连内网地址必然 SocketException，而 `needReauth`
  /// 只在站点回 `code:4` 时才触发 —— 连接层失败根本走不到，于是五个页签
  /// 会一直失败到用户杀进程为止。
  static String _sessionMode = '';

  static String _username = '';
  static String? _trueName;

  /// 当前登录到的真实姓名（授权成功后才有值）。
  static String? get trueName => _trueName;

  /// 当前用户学号（授权时记下）。
  static String get username => _username;

  /// 已有可用会话（不再打网络）。
  static bool get hasSession => _session != null;

  static CampusSession _newSession() {
    _sessionMode = _netModeKey();
    return CampusSession(
      urlRewrite:
          NetMode.current == CampusNetMode.webvpn ? WebVpn.wrapUrl : null,
    );
  }

  /// 会话所属模式与当前模式不一致就丢弃（下次请求会重登）。
  static void _dropSessionIfModeMoved() {
    final s = _session;
    if (s == null || _sessionMode.isEmpty) return;
    if (_sessionMode == _netModeKey()) return;
    s.close();
    _session = null;
    debugPrint('[cprint] 网络模式已从 $_sessionMode 变到 ${_netModeKey()}，'
        '丢弃旧会话');
  }

  /// 网络模式探测错了吗？错就重探一次并返回 true。
  ///
  /// 校外被误判成校内时，请求会直接打内网地址、必然连不上；反过来也一样。
  /// 自愈一次比让用户看到「连不上」要好 —— 而 `ensureFresh` 的 TTL 是 60 秒，
  /// 刚出校门那一次探测结果很可能还是旧的。
  static Future<bool> _netModeMoved() async {
    final before = NetMode.current;
    if (before == CampusNetMode.offline) return false;
    final now = await NetMode.probe(force: true);
    return now != before;
  }

  /// 当前网络模式的短标识，用来给缓存分区。
  ///
  /// 校内罐里是站点自己的 `OSESSIONID`，校外罐里是网关票 —— 互不通用，
  /// 拿错区的罐去试只会白吃一次 `code:4`。所以缓存按模式分开存。
  static String _netModeKey() {
    switch (NetMode.current) {
      case CampusNetMode.direct:
        return 'direct';
      case CampusNetMode.webvpn:
        return 'webvpn';
      case CampusNetMode.offline:
        return 'offline';
    }
  }

  /// 授权：能用缓存就用缓存，不能用就跑一次完整 SSO。
  ///
  /// [password] 不传时自己去读本机保存的密码；读出来是空串（用户关了
  /// 「记住密码」）就返回 [CprintAuthStage.needPassword]，由界面弹一次输入框。
  /// [force] 为 true 时忽略 OSESSIONID 缓存，强制重跑 SSO。
  static Future<CprintAuthResult> authorize({
    String? password,
    bool force = false,
  }) async {
    await NetMode.ensureFresh();
    _dropSessionIfModeMoved();
    if (NetMode.current == CampusNetMode.offline) {
      return const CprintAuthResult(
        CprintAuthStage.offline,
        '既不在校园网内、也连不上学校 VPN。请连接校园网，或先登录 WebVPN 再试。',
      );
    }

    final cfg = await StorageService.loadUserConfig();
    final sno = cfg.username.trim();
    if (sno.isEmpty) {
      return const CprintAuthResult(
        CprintAuthStage.failed,
        '请先登录掌上锡院，再来使用云打印。',
      );
    }
    _username = sno;

    // ① 先用缓存
    //
    // 缓存里是**整份 cookie 罐**（不是一个 cookie 名）：校内是 OSESSIONID，
    // 校外是网关票，两者形状不同、都只能靠 Auth/Check 判定有效性。
    if (!force) {
      final cached =
          await CprintSessionStore.load(sno, mode: _netModeKey());
      if (cached != null && cached.isNotEmpty) {
        final s = _newSession();
        s.importCookies(cached);
        final chk = await _check(s);
        if (chk != null && chk.code == 0) {
          _session = s;
          _trueName = chk.trueName.isEmpty ? null : chk.trueName;
          return CprintAuthResult(CprintAuthStage.ok, '已连接云打印',
              trueName: _trueName);
        }
        // 只在**站点明确说失效**（解析出 code 且不为 0）时清缓存。
        // `_check` 返回 null 通常是网络抖动 / 网关抽风，那种情况下罐可能还是好的，
        // 清掉它等于让用户白等一次完整 SSO —— 得不偿失。
        if (chk != null && chk.code != 0) {
          await CprintSessionStore.clear();
        }
        s.close();
      }
    }

    final pwd = (password ?? cfg.password).trim();
    if (pwd.isEmpty) {
      return const CprintAuthResult(
        CprintAuthStage.needPassword,
        '需要统一认证密码才能连接云打印。这次输入后会用于本次授权。',
      );
    }

    // ② 完整 SSO。必须**同一个会话对象**跑到底 —— 实测单 cookie 罐可行，
    //    而中途换会话会丢掉网关 cookie，校外直接断。
    final s = _newSession();
    try {
      await CasSessionCenter.restore(username: sno);
      var tgt = await CasSessionCenter.ensureTgt(s,
          username: sno, password: pwd);
      if (tgt == null) {
        return CprintAuthResult(
          CprintAuthStage.badCredential,
          _loginFailureText(),
        );
      }

      // 校外先登网关：SSoPage 本身就在内网，不先过网关根本请求不到。
      if (NetMode.current == CampusNetMode.webvpn) {
        final vpnErr = await WebVpn.login(s, tgt);
        if (vpnErr != null) {
          return CprintAuthResult(
            CprintAuthStage.webvpnDown,
            '连不上学校 VPN（$vpnErr）。请先登录 WebVPN，或连接校园网后重试。',
          );
        }
      }

      // ⑤ 整条 302 链一次跟到底
      final st = await _ssoToCprint(s, tgt, pwd);
      if (st == null || st.isEmpty) {
        s.close();
        if (await _netModeMoved()) {
          debugPrint('[cprint] 换票失败，但网络模式变了，重试一次');
          return authorize(password: password, force: true);
        }
        return const CprintAuthResult(
          CprintAuthStage.failed,
          '统一认证没有换到云打印的通行票据，请稍后重试。',
        );
      }
      final chk = await _check(s);
      if (chk == null) {
        return const CprintAuthResult(
          CprintAuthStage.failed,
          '云打印没能授权成功，请稍后重试；一直不行可以先点右上角在网页里打印。',
        );
      }
      if (chk.code == CprintError.noAccount) {
        return const CprintAuthResult(
          CprintAuthStage.failed,
          '你的账号还没有开通云打印。请到图书馆技术部登记后再试。',
        );
      }
      if (chk.code != 0) {
        return CprintAuthResult(
          CprintAuthStage.failed,
          chk.message.isEmpty ? '云打印授权失败（代码 ${chk.code}）' : chk.message,
        );
      }

      // 🔴 这里**不能**再检查 `s.cookies['OSESSIONID']`。
      //
      // 校外走 WebVPN 时站点的 Set-Cookie 会被网关吞掉，罐里只有
      // `wengine_vpn_ticket…`；而同一份罐接着调 Auth/Check 明明是 code:0。
      // 旧实现就在这一行把已经成功的授权判成失败，用户看到
      // 「授权走完了，但站点没有下发会话」（2026-11-25 实机截图 m12060）。
      //
      // 判定标准改成「整罐非空」：`_check` 已经替我们证明会话成立，
      // 罐空意味着连网关票都没拿到，那才是真的没登上。
      final jar = s.exportCookies();
      if (jar.isEmpty) {
        debugPrint('[cprint] 授权链走完但 cookie 罐是空的；'
            'mode=${_netModeKey()} url=${s.cookies.length}');
        return const CprintAuthResult(
          CprintAuthStage.failed,
          '没能连上图书馆云打印的登录状态，请稍后重试。',
        );
      }
      await CprintSessionStore.save(sno, mode: _netModeKey(), cookies: jar);
      debugPrint('[cprint] 会话已缓存：mode=${_netModeKey()} '
          'cookies=${jar.keys.join(",")}');
      _session = s;
      _trueName = chk.trueName.isEmpty ? null : chk.trueName;
      return CprintAuthResult(CprintAuthStage.ok, '已连接云打印',
          trueName: _trueName);
    } on CampusException catch (e) {
      s.close();
      return CprintAuthResult(CprintAuthStage.failed, e.message);
    } catch (e) {
      s.close();
      // 未预期的异常（SocketException / 解析错误 / 超时）。
      // 原始 `$e` 里通常是 `SocketException: OS Error...` 这种，直接显示
      // 只会让人以为 App 坏了，所以按「网络类 / 其它」分开说。
      debugPrint('[cprint] authorize 未预期异常：$e');
      // 网络层失败最常见的原因是「探测说校内、其实在校外」（或反过来）。
      // 重探一次，模式真的变了就整条重跑 —— 否则用户只能看到一个笼统的
      // 「云打印连接失败」，永远等不到它自己好。
      if (password != null || pwd.isNotEmpty) {
        if (await _netModeMoved()) {
          debugPrint('[cprint] 网络模式变了，重试一次');
          return authorize(password: password, force: true);
        }
      }
      final net = e is Exception &&
          (e.toString().contains('SocketException') ||
              e.toString().contains('TimeoutException') ||
              e.toString().contains('HandshakeException') ||
              e.toString().contains('ClientException'));
      return CprintAuthResult(
        CprintAuthStage.failed,
        net
            ? '网络不太稳定，云打印没连上，请稍后重试。'
            : '云打印连接失败，请稍后重试。',
      );
    }
  }

  /// 仅供测试 / 诊断：把 [authorize] 里那段 ①→⑤ 单独暴露出来。
  ///
  /// 为什么需要它：校外走 WebVPN 这条路只能在真机或本机联网时验证，
  /// 而 [authorize] 依赖 NetMode 探测结果，测试里没法把模式摆成 webvpn。
  /// 单独暴露这一跳，「网关包装 + cookie 抓取」这段最容易错的部分就能被真跑一次。
  @visibleForTesting
  static Future<String?> debugSsoToCprint(
    CampusSession session,
    String tgt,
    String password,
  ) =>
      _ssoToCprint(session, tgt, password);

  /// 跑 ①→⑤：SSoPage → authcenter → doAuth。返回 ST（成功时非空）。
  ///
  /// 单独抽出来是为了**失败时能重试一次**：TGT 有可能是别处用掉的死票，
  /// 清掉重登一次通常就好，而这比让用户看到「授权失败」体验好得多。
  static Future<String?> _ssoToCprint(
      CampusSession s, String tgt, String password) async {
    // 🔴 `backurl` 是**必填**的。少了它服务端不是「忽略参数」，
    //    而是把整个 /Auth/SSoPage 当成不存在的 action 直接 404：
    //    {"Message":"No HTTP resource was found that matches the request URI ..."}
    //    2026-11-25 实机踩到（vcode42 的「云打印入口返回 404」就是这个），
    //    用 curl 对拍确认：无 backurl → 404，带 backurl → 200 + 授权地址。
    final r = await s.get(
      '$_api/Auth/SSoPage?backurl=${Uri.encodeComponent(backUrl)}',
      headers: const {'Accept': 'application/json, text/plain, */*'},
    );
    if (!r.ok) {
      // 技术细节只进日志。用户看到「云打印入口返回 404」既不懂也帮不上忙，
      // 实机截图里正是这句话（m10676）。
      debugPrint('[cprint] SSoPage HTTP ${r.statusCode}');
      throw CampusException('图书馆云打印这段时间连不上，请过一会儿再试。');
    }
    final j = CampusSession.tryJson(r.body);
    final authUrl = (j?['result'] ?? '').toString();
    if (authUrl.isEmpty) {
      debugPrint('[cprint] SSoPage 无 result：${r.body.length} 字节');
      throw CampusException('图书馆云打印改版了，暂时连不上，请过一会儿再试。');
    }

    // ② 拿 service：Location 里 `service=` 后面那串（urlencoded）
    final step = await s.get(authUrl, followRedirects: false);
    var service = '';
    final loc = step.location ?? '';
    if (loc.isNotEmpty) {
      final q = Uri.tryParse(loc)?.queryParameters ?? const <String, String>{};
      service = (q['service'] ?? '').trim();
    }
    if (service.isEmpty) {
      // 有的部署直接回 200 + 一段 JS 跳转，这里不猜，直接报错
      debugPrint('[cprint] authcenter 无 service：status=${step.statusCode} loc=$loc');
      throw CampusException('学校统一认证没有正常跳转，请稍后重试。');
    }

    // ③④ 只换票不消费
    var st = await CasSessionCenter.stFor(s, service);
    if (st == null) {
      // TGT 废了：重登一次再换
      final again = await CasSessionCenter.ensureTgt(s,
          username: _username, password: password);
      if (again == null) throw CampusException('统一认证票据已失效，请重新授权');
      st = await CasSessionCenter.stFor(s, service);
    }
    if (st == null) throw CampusException('换不到云打印的通行票据');

    // ⑤ doAuth 之后系统会连续 302 三次，最后一跳下发 OSESSIONID。
    //    这里**跟随重定向**，让 CampusSession 逐跳抓 Set-Cookie。
    final sep = service.contains('?') ? '&' : '?';
    final chain = await s.get(
      '$service${sep}ticket=${Uri.encodeComponent(st)}',
      headers: {'Referer': '${CasClient.casBase}/'},
    );
    if (!chain.ok) {
      debugPrint('[cprint] doAuth HTTP ${chain.statusCode}');
      throw CampusException('图书馆云打印登录没走完，请重新授权一次。');
    }
    return st;
  }

  /// 校验会话是否真的有效（`code:0`）。
  ///
  /// 用 GET 而不是站点前端那样的 POST：实测 GET 稳定返回 JSON，而 POST 在
  /// 没有 `Content-Length` 时会被服务端回 411（`dart:io` 发空 body 时不保证带上）。
  static Future<_CheckResult?> _check(CampusSession s) async {
    final r = await s.get(
      '$_api/Auth/Check?timestamp=${DateTime.now().millisecondsSinceEpoch}',
    );
    final j = CampusSession.tryJson(r.body);
    if (j == null) return null;
    final result = j['result'];
    var name = '';
    if (result is Map) {
      name = (result['szTrueName'] ?? result['szLogonName'] ?? '').toString();
    }
    return _CheckResult(
      code: _asInt(j['code']),
      message: (j['message'] ?? '').toString(),
      trueName: name,
    );
  }

  /// 拉一次扫描件列表。会话失效（`code:4`）时**自动重授权并重试一次**。
  static Future<CprintScanResult> list() async {
    final first = await _listOnce();
    if (!first.needReauth) return first;
    final again = await authorize(force: true);
    if (!again.ok) {
      return CprintScanResult(
        errorCode: CprintError.notLoggedIn,
        message: again.message,
        items: const [],
      );
    }
    return _listOnce();
  }

  static Future<CprintScanResult> _listOnce() async {
    final s = _session;
    if (s == null) {
      return const CprintScanResult(
        errorCode: CprintError.notLoggedIn,
        message: '还没有连接云打印',
        items: [],
      );
    }
    try {
      final r = await s.get(
        '$_api/Scan/Get?timestamp=${DateTime.now().millisecondsSinceEpoch}',
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null) {
        return CprintScanResult(
          errorCode: -1,
          message: '云打印返回的内容看不懂，请稍后重试。',
          items: const [],
        );
      }
      final parsed = CprintScanItem.parseList(j);
      // 站点忽略 `sort` 参数，排序必须客户端做（复刻它的 `x_sorttime`）。
      //
      // ⚠️ 不能原地 `parsed.items.sort(...)`：账号里**没有扫描件**时
      // `parseList` 返回的是 `const CprintScanResult(items: <CprintScanItem>[])`，
      // 那是个不可变列表，原地排序会抛
      // `Unsupported operation: Cannot modify an unmodifiable list`
      // —— 「打开扫描件」直接崩掉（2026-11-26 真实网络实测到）。
      final sorted = [...parsed.items]
        ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
      return CprintScanResult(
        errorCode: parsed.errorCode,
        message: parsed.message,
        items: sorted,
      );
    } on CampusException catch (e) {
      return CprintScanResult(
          errorCode: -1, message: e.message, items: const []);
    }
  }

  /// 删除一份扫描件。只能删自己名下、且没被别处标记为过期的。
  static Future<CprintScanResult> delete(String jobId) async {
    final first = await _deleteOnce(jobId);
    if (!first.needReauth) return first;
    final again = await authorize(force: true);
    if (!again.ok) {
      return CprintScanResult(
          errorCode: CprintError.notLoggedIn,
          message: again.message,
          items: const []);
    }
    return _deleteOnce(jobId);
  }

  static Future<CprintScanResult> _deleteOnce(String jobId) async {
    final s = _session;
    if (s == null) {
      return const CprintScanResult(
          errorCode: CprintError.notLoggedIn, message: '还没有连接云打印', items: []);
    }
    try {
      final r = await s.postJson('$_api/Scan/Del', {'dwJobId': jobId});
      final j = CampusSession.tryJson(r.body);
      if (j == null) {
        return const CprintScanResult(
            errorCode: -1, message: '删除失败：云打印没有返回可识别的内容', items: []);
      }
      final code = _asInt(j['code']);
      // 🔴 这个接口失败时 `message` 是空串，不能靠它，只能按 code 映射。
      final msg = code == 0
          ? '已删除'
          : code == CprintError.deleteFailed
              ? '删除失败，请稍后重试'
              : '删除失败（代码 $code）';
      return CprintScanResult(errorCode: code, message: msg, items: const []);
    } on CampusException catch (e) {
      return CprintScanResult(errorCode: -1, message: e.message, items: const []);
    }
  }

  // ───────────────────────── 云端打印任务 ─────────────────────────

  /// 上传一个文件去打印（网页版「云打印」页）。
  ///
  /// ## 三个实测出来的硬约束（2026-11-25，全部用真账号打过）
  ///
  /// 1. **必须 `/api/client/CloudPrint/Upload`**。网页版 JS 里写的是不带 /api 的
  ///    那条（`cp_cprint.js:149`），实测 404 —— 那个 JS 是给另一套部署的。
  /// 2. **PDF 在这台服务器上会挂死**：同一个 URL 传 PDF 会 45~120 秒超时且任务
  ///    不进队列，传 PNG/JPG 秒回。所以界面上要劝用户「PDF 先转成图片」。
  /// 3. **结果是 302 的 Location**：`result.html?code=0&fee=20&message=`，
  ///    `fee` 单位是分。接口从头到尾不返回 JSON。
  ///
  /// [color] true=彩色；[paperId] -1=不指定 / 9=A4 / 8=A3；
  static Future<CprintUploadResult> upload({
    required String fileName,
    required List<int> bytes,
    String? contentType,
    bool color = false,
    int paperId = -1,
    CprintDuplex duplex = CprintDuplex.single,
    int copies = 1,
  }) async {
    final first = await _uploadOnce(
      fileName: fileName,
      bytes: bytes,
      contentType: contentType,
      color: color,
      paperId: paperId,
      duplex: duplex,
      copies: copies,
    );
    if (first.code != CprintError.notLoggedIn) return first;
    final again = await authorize(force: true);
    if (!again.ok) return CprintUploadResult(code: -1, feeFen: 0, message: again.message);
    return _uploadOnce(
      fileName: fileName,
      bytes: bytes,
      contentType: contentType,
      color: color,
      paperId: paperId,
      duplex: duplex,
      copies: copies,
    );
  }

  @visibleForTesting
  static Map<String, String> uploadFields({
    required bool color,
    required int paperId,
    required CprintDuplex duplex,
    required int copies,
  }) =>
      {
        'dwColor': color ? '2' : '1',
        'dwPaperId': '$paperId',
        'dwDuplex': duplex.uploadValue,
        'dwFrom': '0',
        'dwTo': '0',
        'dwCopies': '${copies < 1 ? 1 : copies}',
        'BackURL': uploadBackUrl,
      };

  static Future<CprintUploadResult> _uploadOnce({
    required String fileName,
    required List<int> bytes,
    String? contentType,
    required bool color,
    required int paperId,
    required CprintDuplex duplex,
    required int copies,
  }) async {
    final s = _session;
    if (s == null) {
      return CprintUploadResult(
          code: CprintError.notLoggedIn, feeFen: 0, message: '还没有连接云打印');
    }
    try {
      // 字段顺序照抄网页版 FormData 的追加顺序，服务端对顺序没要求，
      // 但真机出问题时能少一个变量。
      final fields = uploadFields(
        color: color,
        paperId: paperId,
        duplex: duplex,
        copies: copies,
      );
      final r = await s.postMultipart(
        '$_api/CloudPrint/Upload',
        fields: fields,
        fileField: 'szPath',
        fileName: fileName,
        fileBytes: bytes,
        fileContentType: contentType ?? 'application/octet-stream',
        // 🔴 不能跟随：结果就在 302 的 Location 里，跟过去只剩一个空 HTML。
        followRedirects: false,
      );
      return uploadResponse(r);
    } on CampusException catch (ex) {
      return CprintUploadResult(code: -1, feeFen: 0, message: ex.message, checkQueue: true);
    }
  }

  @visibleForTesting
  static CprintUploadResult uploadResponse(CampusBytesResponse response) {
    final status = response.statusCode;
    CprintUploadResult failure(String message, {int code = -1, bool checkQueue = false}) =>
        CprintUploadResult(code: code, feeFen: 0, message: message, checkQueue: checkQueue);
    if (status == 413) return failure('文件过大，请压缩后再上传。');
    if (status == 415) return failure('云打印不支持该格式，图片请另存为 JPG 或 PNG。');
    if (status == 401) {
      return failure('请重新连接云打印。', code: CprintError.notLoggedIn);
    }
    if (status >= 500 || status == 408) {
      return failure('学校云打印服务暂时异常（HTTP $status）。', checkQueue: true);
    }
    if (status >= 400) return failure('云打印未接受文件（HTTP $status），请检查文件或稍后再试。');
    final location = response.location ?? '';
    if (location.isNotEmpty) {
      final result = CprintUploadResult.parseLocation(location);
      if (result != CprintUploadResult.failed) {
        if (result.ok || result.message.isNotEmpty) return result;
        return failure('云打印未接受文件（${result.code}），请核对文件格式。', code: result.code);
      }
    } else if (status >= 200 && status < 300) {
      final json = CampusSession.tryJson(
          const Utf8Decoder(allowMalformed: true).convert(response.bytes));
      final code = int.tryParse('${json?['code']}');
      if (code == 0) {
        final job = json?['result'];
        return CprintUploadResult(
            code: 0,
            message: '',
            feeFen: job is Map ? _asInt(job['dwFee'] ?? job['fee']) : 0);
      }
      if (code != null) {
        final message = json?['message'] ?? json?['msg'];
        return failure(
            message is String && message.trim().isNotEmpty
                ? message.trim()
                : '云打印未接受文件（$code）。',
            code: code);
      }
    }
    return failure('未收到有效上传结果。', checkQueue: true);
  }

  /// 打印任务列表（网页版「打印文档」页）。会话失效自动重授权一次。
  static Future<CprintJobResult> printJobs() async {
    final first = await _printJobsOnce();
    if (!first.needReauth) return first;
    final again = await authorize(force: true);
    if (!again.ok) {
      return CprintJobResult(errorCode: CprintError.notLoggedIn, message: again.message);
    }
    return _printJobsOnce();
  }

  static Future<CprintJobResult> _printJobsOnce() async {
    final s = _session;
    if (s == null) {
      return const CprintJobResult(errorCode: CprintError.notLoggedIn, message: '还没有连接云打印');
    }
    try {
      final r = await s.get(
        '$_api/PrintJob/Get?timestamp=${DateTime.now().millisecondsSinceEpoch}',
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null) {
        return CprintJobResult(
            errorCode: -1, message: '打印任务返回的内容看不懂，请稍后重试。');
      }
      final code = _asInt(j['code']);
      if (code != 0) {
        return CprintJobResult(
          errorCode: code,
          message: code == CprintError.notLoggedIn
              ? '登录状态已失效，请重新授权'
              : '打印任务读取失败，请稍后重试。',
        );
      }
      return CprintJobResult(errorCode: 0, message: '', jobs: CprintPrintJob.parseList(j));
    } on CampusException catch (ex) {
      return CprintJobResult(errorCode: -1, message: ex.message);
    }
  }

  /// 删一条打印任务。`dwOldJobId` 要一起传（网页版就是传同一个 id）。
  static Future<CprintScanResult> deletePrintJob(String jobId) async {
    final first = await _deletePrintJobOnce(jobId);
    if (!first.needReauth) return first;
    final again = await authorize(force: true);
    if (!again.ok) {
      return CprintScanResult(
          errorCode: CprintError.notLoggedIn, message: again.message, items: const []);
    }
    return _deletePrintJobOnce(jobId);
  }

  static Future<CprintScanResult> _deletePrintJobOnce(String jobId) async {
    final s = _session;
    if (s == null) {
      return const CprintScanResult(
          errorCode: CprintError.notLoggedIn, message: '还没有连接云打印', items: []);
    }
    try {
      final r = await s.postJson(
          '$_api/PrintJob/Del', {'dwJobId': jobId, 'dwOldJobId': jobId});
      final j = CampusSession.tryJson(r.body);
      if (j == null) {
        return const CprintScanResult(
            errorCode: -1, message: '删除失败：云打印没有返回可识别的内容', items: []);
      }
      final code = _asInt(j['code']);
      final raw = '${j['message'] ?? ''}'.trim();
      final msg = code == 0
          ? '已删除'
          : raw.isNotEmpty
              ? raw
              : '删除失败（代码 $code）';
      return CprintScanResult(errorCode: code, message: msg, items: const []);
    } on CampusException catch (ex) {
      return CprintScanResult(errorCode: -1, message: ex.message, items: const []);
    }
  }

  /// 取某一页预览图（PNG 的 base64）。没有预览时返回 null。
  ///
  /// 站点返回 `{"code":0,"result":"iVBORw0KGgo…"}`，界面自己拼
  /// `data:image/png;base64,` 给 `Image.memory` 之前先 base64Decode。
  static Future<Uint8List?> previewPage({
    required String jobId,
    required String createTime,
    int pageNo = 1,
  }) async {
    var bytes = await _previewOnce(jobId: jobId, createTime: createTime, pageNo: pageNo);
    if (bytes != null) return bytes;
    final again = await authorize(force: true);
    if (!again.ok) return null;
    return _previewOnce(jobId: jobId, createTime: createTime, pageNo: pageNo);
  }

  static Future<Uint8List?> _previewOnce({
    required String jobId,
    required String createTime,
    required int pageNo,
  }) async {
    final s = _session;
    if (s == null) return null;
    try {
      final r = await s.get(
        '$_api/PrintJob/PreviewPage?timestamp=${DateTime.now().millisecondsSinceEpoch}'
        '&dwJobId=$jobId&dwCreateTime=$createTime&pageNo=$pageNo',
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null) return null;
      final b64 = '${j['result'] ?? ''}'.trim();
      if (b64.isEmpty) return null;
      return base64Decode(b64);
    } catch (ex) {
      debugPrint('[cprint] preview 失败：$ex');
      return null;
    }
  }

  // ───────────────────────── 打印点 ─────────────────────────

  /// 打印点（网页版「打印点」页）：服务商 + 每台机器的状态。
  static Future<CprintStationResult> stations() async {
    final first = await _stationsOnce();
    if (!first.needReauth) return first;
    final again = await authorize(force: true);
    if (!again.ok) {
      return CprintStationResult(
          errorCode: CprintError.notLoggedIn, message: again.message);
    }
    return _stationsOnce();
  }

  static Future<CprintStationResult> _stationsOnce() async {
    final s = _session;
    if (s == null) {
      return const CprintStationResult(
          errorCode: CprintError.notLoggedIn, message: '还没有连接云打印');
    }
    try {
      final rs = await s.get('$_api/Station/GetSrvList');
      final js = CampusSession.tryJson(rs.body);
      final srvs = js == null ? const <CprintSrv>[] : CprintSrv.parseList(js);
      final rl = await s.get(
        '$_api/Station/GetList?timestamp=${DateTime.now().millisecondsSinceEpoch}',
      );
      final jl = CampusSession.tryJson(rl.body);
      if (jl == null) {
        return CprintStationResult(
            errorCode: -1, message: '打印点返回的内容看不懂，请稍后重试。');
      }
      final code = _asInt(jl['code']);
      if (code != 0) {
        return CprintStationResult(
          errorCode: code,
          message: code == CprintError.notLoggedIn
              ? '登录状态已失效，请重新授权'
              : '打印点读取失败，请稍后重试。',
        );
      }
      return CprintStationResult(
        errorCode: 0,
        message: '',
        srvs: srvs,
        stations: CprintStation.parseList(jl),
      );
    } on CampusException catch (ex) {
      return CprintStationResult(errorCode: -1, message: ex.message);
    }
  }

  // ───────────────────────── 使用记录 ─────────────────────────

  /// 使用记录（网页版「使用记录」页）。
  ///
  /// [type] 1=打印记录 / 4=扫描记录 / 2=复印记录（站点 `data-type` 原值）。
  /// 日期传 `yyyyMMdd`；不传时按网页版默认给「今天往前 1000 天 ~ 今天」。
  static Future<CprintRecordPage> records({
    int type = 1,
    String begin = '',
    String end = '',
    int pageNo = 1,
    int rowCount = 15,
  }) async {
    final first =
        await _recordsOnce(type: type, begin: begin, end: end, pageNo: pageNo, rowCount: rowCount);
    if (!first.needReauth) return first;
    final again = await authorize(force: true);
    if (!again.ok) {
      return CprintRecordPage(
        items: const [],
        pageNo: 1,
        totalPage: 0,
        errorCode: CprintError.notLoggedIn,
        message: again.message,
      );
    }
    return _recordsOnce(type: type, begin: begin, end: end, pageNo: pageNo, rowCount: rowCount);
  }

  static Future<CprintRecordPage> _recordsOnce({
    required int type,
    required String begin,
    required String end,
    required int pageNo,
    required int rowCount,
  }) async {
    final s = _session;
    if (s == null) {
      return const CprintRecordPage(
        items: [],
        pageNo: 1,
        totalPage: 0,
        errorCode: CprintError.notLoggedIn,
        message: '还没有连接云打印',
      );
    }
    try {
      final r = await s.postJson(
        '$_api/Report/DetailPageEx?timestamp=${DateTime.now().millisecondsSinceEpoch}',
        {
          'dwBeginDate': begin,
          'dwEndDate': end,
          'dwType': type,
          'dwPageNo': pageNo,
          'dwRowCount': rowCount,
        },
      );
      final j = CampusSession.tryJson(r.body);
      if (j == null) {
        return const CprintRecordPage(
          items: [],
          pageNo: 1,
          totalPage: 0,
          errorCode: -1,
          message: '使用记录返回的内容看不懂，请稍后重试。',
        );
      }
      final page = CprintRecordPage.parse(j);
      if (page.errorCode != 0) {
        return CprintRecordPage(
          items: const [],
          pageNo: page.pageNo,
          totalPage: page.totalPage,
          errorCode: page.errorCode,
          message: page.errorCode == CprintError.notLoggedIn
              ? '登录状态已失效，请重新授权'
              : '使用记录读取失败，请稍后重试。',
        );
      }
      return page;
    } on CampusException catch (ex) {
      return CprintRecordPage(
        items: const [],
        pageNo: 1,
        totalPage: 0,
        errorCode: -1,
        message: ex.message,
      );
    }
  }

  /// 下载用的会话（下载器拿它发 `Scan/Download`）。
  static CampusSession? get session => _session;

  /// 清空所有状态：退出登录 / 换账号 / 会话彻底失效时调。
  static Future<void> clear() async {
    _session?.close();
    _session = null;
    _trueName = null;
    _username = '';
    await CprintSessionStore.clear();
  }

  /// 只清站点会话、保留身份（换密码重授权时用）。
  static Future<void> clearSessionOnly() async {
    _session?.close();
    _session = null;
    await CprintSessionStore.clear();
  }

  /// CAS 登录失败时给用户看的文案（区分「密码错」和「被锁」）。
  static String _loginFailureText() {
    final st = CasSessionCenter.lastLoginStatus;
    switch (st) {
      case CasClient.badCredential:
        return '统一认证密码不对，请到「我的 → 登录」里改一下密码';
      case CasClient.locked:
        return '账号被临时锁定，请等一会儿再试（别连续重试，会越锁越久）';
      case CasClient.throttled:
        return '登录太频繁，请等 8 秒再试';
      default:
        return '统一认证登录失败，请检查网络后重试';
    }
  }

  static int _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('${v ?? ''}') ?? 0;
  }
}

/// `Auth/Check` 的解析结果（内部用，不暴露给页面）。
class _CheckResult {
  final int code;
  final String message;
  final String trueName;

  const _CheckResult({
    required this.code,
    required this.message,
    required this.trueName,
  });
}
