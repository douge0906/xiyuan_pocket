part of '../cainiao_page.dart';

extension _TaobaoLogin on _CainiaoPageState {
  Future<bool> _confirm(String title, String text, String action) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => EntryDialog(
        title: S.tr(title),
        action: S.tr(action),
        onSave: () => Navigator.of(ctx).pop(true),
        children: [
          Text(S.tr(text),
              style: TextStyle(
                  fontSize: AppTheme.fontBody,
                  height: 1.6,
                  color: ctx.textSecondary))
        ],
      ),
    );
    return result == true;
  }

  void _loginError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(S.tr(message))));
  }

  Future<_LoginOutcome?> _requestLogin(
      CainiaoLoginClient login, CainiaoEpoch start) async {
    final host = context;
    final accepted = await _confirm(
        '登录前请了解',
        '手机将直接连接淘宝和菜鸟，使用淘宝短信验证码登录，读取你名下的包裹与身份码。掌上锡院服务器不经手这些数据。淘宝登录态仅保存在本机，退出时清除。',
        '继续登录');
    if (!accepted || !host.mounted || start != CainiaoStore.epoch) return null;
    final result = await showDialog<_LoginOutcome>(
      context: host,
      barrierDismissible: false,
      builder: (_) => _LoginDialog(login: login),
    );
    if (!_active(start) || result == null) return null;
    final url = result.webUrl;
    if (url == null) return result;
    if (result.webLogin) login.reset();
    // 验证之前必须清掉上一个用户的网页会话。无法确认时不要继续复用。
    final clean = await CainiaoStore.clearWebSession();
    if (!host.mounted || start != CainiaoStore.epoch) return null;
    if (!clean) {
      _loginError('安全验证暂时不可用，请稍后重试');
      return null;
    }
    try {
      final ok = await Navigator.of(host).push<bool>(MaterialPageRoute(
        builder: (_) =>
            _TaobaoWebPage(url: url, login: login, webLogin: result.webLogin),
      ));
      if (!_active(start) || ok != true) return null;
      return result;
    } finally {
      await CainiaoStore.clearWebSession();
    }
  }
}

class _LoginOutcome {
  const _LoginOutcome(
      {required this.mobileTail, required this.nick, this.webUrl})
      : webLogin = false;
  _LoginOutcome.web()
      : mobileTail = '',
        nick = '',
        webUrl = CainiaoLoginClient.webLoginUri,
        webLogin = true;
  final String mobileTail;
  final String nick;
  final Uri? webUrl;
  final bool webLogin;
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.login});
  final CainiaoLoginClient login;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _start = CainiaoStore.epoch;
  String? _error;
  String? _sentTo;
  bool _busy = false;
  bool _sending = false;
  int _cooldown = 0;
  Timer? _cooldownTimer;
  List<CainiaoLoginAccount> _accounts = const [];
  CainiaoLoginAccount? _choice;

  bool get _active => mounted && _start == CainiaoStore.epoch;
  bool get _blocked => _busy || _sending;
  bool get _selecting => _accounts.isNotEmpty;

  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_dismiss);
    CainiaoStore.revision.addListener(_dismiss);
  }

  void _dismiss() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_dismiss);
    CainiaoStore.revision.removeListener(_dismiss);
    _cooldownTimer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  void _clearError(String _) {
    if (_error != null) setState(() => _error = null);
  }

  void _startCooldown() {
    _cooldown = 60;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!_active) return t.cancel();
      setState(() {
        _cooldown--;
        if (_cooldown <= 0) t.cancel();
      });
    });
  }

  Future<void> _send() async {
    if (!_active || _blocked || _cooldown > 0) return;
    final phone = _phone.text.trim();
    if (!RegExp(r'^1\d{10}$').hasMatch(phone)) {
      setState(() => _error = '请输入 11 位手机号');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _sentTo = null;
      _code.clear();
    });
    try {
      final err = await widget.login.sendSms(phone);
      if (!_active) return;
      if (err == null) {
        _sentTo = phone;
        _startCooldown();
      }
      setState(() => _error = err);
    } catch (error) {
      if (_active) {
        setState(() => _error = CainiaoLoginClient.failureMessage(error));
      }
    } finally {
      if (_active) setState(() => _sending = false);
    }
  }

  Future<void> _submit() async {
    if (!_active || _blocked) return;
    final login = widget.login;
    final phone = _phone.text.trim();
    final code = _code.text.trim();
    if (!_selecting) {
      if (!RegExp(r'^1\d{10}$').hasMatch(phone)) {
        setState(() => _error = '请输入 11 位手机号');
        return;
      }
      if (_sentTo != phone) {
        setState(() => _error = '请先获取验证码');
        return;
      }
      if (code.length != 4) {
        setState(() => _error = '请输入 4 位验证码');
        return;
      }
    } else if (_choice == null) {
      setState(() => _error = '请选择要登录的淘宝账号');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      CainiaoLoginResult result;
      if (_selecting) {
        result =
            await login.selectAccount(login.selectReturnUrl, _choice!.uniqId);
      } else {
        final err = await login.verifySms(phone, code);
        if (!_active) return;
        if (err != null) {
          setState(() => _error = err);
          return;
        }
        result = await login.continueAfterVerify(login.lastLoginBody);
        if (!_active) return;
        if (result.stage == CainiaoLoginStage.needSelect) {
          if (result.accounts.length > 1) {
            _cooldownTimer?.cancel();
            _code.clear();
            setState(() => _accounts = result.accounts);
            return;
          }
          if (result.accounts.length == 1) {
            _choice = result.accounts.single;
            result = await login.selectAccount(
                login.selectReturnUrl, _choice!.uniqId);
          }
        }
      }
      if (!mounted || _start != CainiaoStore.epoch) return;
      final nick = _choice?.nick ?? '';
      final tail = phone.substring(phone.length - 4);
      if (result.stage == CainiaoLoginStage.riskCheck) {
        final risk = Uri.tryParse(result.riskUrl ?? login.lastRiskUrl ?? '');
        if (risk == null || !CainiaoLoginClient.trustedLoginUri(risk)) {
          setState(() => _error = '安全验证暂时不可用，请稍后重试');
          return;
        }
        Navigator.of(context)
            .pop(_LoginOutcome(mobileTail: tail, nick: nick, webUrl: risk));
      } else if (result.ok) {
        Navigator.of(context).pop(_LoginOutcome(mobileTail: tail, nick: nick));
      } else {
        setState(() =>
            _error = result.message.isEmpty ? '登录没有成功，请重试' : result.message);
      }
    } catch (error) {
      if (_active) {
        setState(() => _error = CainiaoLoginClient.failureMessage(error));
      }
    } finally {
      if (_active) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final compact =
        keyboard > 0 && MediaQuery.sizeOf(context).height - keyboard < 500;
    return PopScope(
      canPop: !_blocked,
      child: EntryDialog(
        key: ValueKey(_selecting),
        title: S.tr(_selecting ? '选择淘宝账号' : '登录淘宝'),
        pinActionAboveKeyboard: !_selecting,
        action: S.tr('登录'),
        onSave: _submit,
        busy: _blocked,
        error: _error == null ? null : S.tr(_error!),
        children: [
          if (_selecting) ...[
            for (final (index, account) in _accounts.indexed)
              RadioListTile<CainiaoLoginAccount>(
                contentPadding: EdgeInsets.zero,
                value: account,
                groupValue: _choice,
                title: Text(account.nick.trim().isEmpty
                    ? '${S.tr('未命名账号')} ${index + 1}'
                    : account.nick),
                subtitle: account.lastActive.isEmpty
                    ? null
                    : Text(account.lastActive),
                onChanged: _blocked
                    ? null
                    : (value) => setState(() {
                          _choice = value;
                          _error = null;
                        }),
              ),
          ] else ...[
            if (!compact) ...[
              Row(children: [
                const DeerArt(EmptyArtVariant.lock, scenery: false, size: 56),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(S.tr('短信登录淘宝，仅读取本人的包裹和身份码。'),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: context.textSecondary,
                            height: 1.5))),
              ]),
              const SizedBox(height: 14),
            ],
            TextField(
                controller: _phone,
                onChanged: (value) {
                  _clearError(value);
                  if (_sentTo != value && _code.text.isNotEmpty) _code.clear();
                },
                textInputAction: TextInputAction.next,
                enabled: !_blocked,
                keyboardType: TextInputType.phone,
                maxLength: 11,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: EntryDialog.field(context, S.tr('手机号'))
                    .copyWith(prefixText: '+86 ', counterText: '')),
            const SizedBox(height: 10),
            TextField(
                controller: _code,
                onChanged: _clearError,
                onSubmitted: (_) => _submit(),
                textInputAction: TextInputAction.done,
                enabled: !_blocked,
                keyboardType: TextInputType.number,
                maxLength: 4,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: EntryDialog.field(context, S.tr('4 位验证码'),
                        icon: Icons.pin_outlined)
                    .copyWith(counterText: '')),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _blocked || _cooldown > 0 ? null : _send,
              child: Text(_cooldown > 0
                  ? S.trArgs('{n} 秒后可重新获取', {'n': _cooldown})
                  : S.tr(_sending ? '发送中' : '获取验证码')),
            ),
          ],
          if (Theme.of(context).platform == TargetPlatform.android)
            TextButton(
              onPressed: _blocked
                  ? null
                  : () {
                      if (!_active) return;
                      FocusScope.of(context).unfocus();
                      Navigator.of(context).pop(_LoginOutcome.web());
                    },
              child: Text(S.tr('改用淘宝网页登录')),
            ),
        ],
      ),
    );
  }
}

/// 由用户直接在淘宝完成登录或安全验证。网页登录不传入弹窗中的手机号或验证码。
class _TaobaoWebPage extends StatefulWidget {
  const _TaobaoWebPage(
      {required this.url, required this.login, required this.webLogin});
  final Uri url;
  final CainiaoLoginClient login;
  final bool webLogin;

  @override
  State<_TaobaoWebPage> createState() => _TaobaoWebPageState();
}

class _TaobaoWebPageState extends State<_TaobaoWebPage> {
  static const _cookieUrls = [
    'https://www.taobao.com',
    'https://login.m.taobao.com',
    'https://h5api.m.taobao.com',
    'https://pages-fast.m.taobao.com',
    'https://www.cainiao.com',
  ];
  final _start = CainiaoStore.epoch;
  WebViewController? _ctl;
  bool _saving = false;
  bool _failed = false;
  bool get _active => mounted && _start == CainiaoStore.epoch;

  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_dismiss);
    CainiaoStore.revision.addListener(_dismiss);
    _init();
  }

  void _dismiss() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(false);
    }
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_dismiss);
    CainiaoStore.revision.removeListener(_dismiss);
    super.dispose();
  }

  bool _trusted(String? url) {
    final uri = Uri.tryParse(url ?? '');
    return uri != null && CainiaoLoginClient.trustedLoginUri(uri);
  }

  Future<void> _init() async {
    try {
      final ctl = WebViewController();
      await ctl.setJavaScriptMode(JavaScriptMode.unrestricted);
      await ctl.setBackgroundColor(Colors.white);
      await ctl.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) => _trusted(request.url)
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
        onPageFinished: (url) {
          if (_trusted(url)) unawaited(_tryCollect());
        },
        onWebResourceError: (error) {
          if (_active && error.isForMainFrame == true) {
            setState(() => _failed = true);
          }
        },
      ));
      if (!_active) return;
      setState(() => _ctl = ctl);
      await ctl.loadRequest(widget.url);
    } catch (_) {
      if (_active) setState(() => _failed = true);
    }
  }

  Future<void> _tryCollect({bool manual = false}) async {
    final ctl = _ctl;
    if (!_active || _saving || _failed || ctl == null) return;
    setState(() => _saving = true);
    try {
      final current = await ctl.currentUrl();
      if (!_active || !_trusted(current)) return;
      final headers = <String>[];
      for (final url in _cookieUrls) {
        if (!_active) return;
        final header = await const MethodChannel('wxxy/cainiao_cookie')
            .invokeMethod<String>('cookie', {'url': url});
        if (header != null && header.isNotEmpty) headers.add(header);
      }
      if (!_active || _failed || !_trusted(await ctl.currentUrl())) {
        return;
      }
      if (!mounted || _start != CainiaoStore.epoch) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (widget.login.acceptWebSession(headers)) {
        Navigator.of(context).pop(true);
      } else if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(S.tr('尚未收到登录结果，请先在淘宝页面完成验证')),
        ));
      }
    } catch (_) {
      if (_active) setState(() => _failed = true);
    } finally {
      if (_active) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = _ctl;
    return StyledPageScaffold(
      appBar: AppBar(
          centerTitle: true,
          title: Text(S.tr(widget.webLogin ? '淘宝网页登录' : '完成安全验证'))),
      body: SafeArea(
          child: _failed
              ? Center(
                  child: Text(S.tr(widget.webLogin
                      ? '淘宝登录页暂时无法打开，请稍后重试'
                      : '安全验证暂时不可用，请稍后重试')))
              : ctl == null
                  ? const LoadingState(rows: 3)
                  : Column(children: [
                      Expanded(child: WebViewWidget(controller: ctl)),
                      TextButton(
                          onPressed:
                              _saving ? null : () => _tryCollect(manual: true),
                          child: Text(
                              S.tr(widget.webLogin ? '我已完成登录' : '我已完成验证'))),
                    ])),
    );
  }
}
