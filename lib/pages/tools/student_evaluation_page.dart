import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/app_locale.dart';
import '../../services/campus/aolan_captcha_solver.dart';
import '../../services/student_evaluation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/entry_dialog.dart';
import '../../widgets/style_chrome.dart';

class StudentEvaluationPage extends StatefulWidget {
  const StudentEvaluationPage(
      {super.key, this.initialRole, this.peers = false});
  final StudentEvaluationKind? initialRole;
  final bool peers;

  @override
  State<StudentEvaluationPage> createState() => _StudentEvaluationPageState();
}

class _StudentEvaluationPageState extends State<StudentEvaluationPage>
    with WidgetsBindingObserver {
  WebViewController? _web;
  Timer? _poll, _slowTimer;
  bool _slow = false, _foreground = true;
  void _watchLoad() {
    _slow = false;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && _screen == 'loading') setState(() => _slow = true);
    });
  }

  void _scheduleRead() {
    _poll?.cancel();
    if (!mounted ||
        !_foreground ||
        _web == null ||
        _screen == 'error' ||
        _screen == 'loading') {
      return;
    }
    final stable =
        {'form', 'peerGrid', 'peerBlocked', 'login'}.contains(_screen);
    _poll = Timer(Duration(milliseconds: stable ? 3000 : 1000), () async {
      await _refresh();
      _scheduleRead();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _poll?.cancel();
    if (_foreground && mounted && _web != null) {
      unawaited(_refresh());
      _scheduleRead();
    }
  }

  EvaluationCredentials? _saved;
  EvaluationCredentials? _verifying;
  EvaluationForm? _form;
  StudentEvaluationKind? _pendingRole;
  String? _submitted;
  String? _loginStamp;
  String _screen = 'loading';
  int _pageRevision = 0;
  int? _credentialsRevision;
  int? _captchaRevision;
  bool _autoFilled = false;
  bool _recognizingCaptcha = false;
  bool _reading = false;
  bool _triedPeer = false;
  Map<String, dynamic> _peer = const {};
  bool _reviewing = false;
  bool _saving = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supported) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_initialize());
    }
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    setState(() => _screen = 'loading');
    _watchLoad();
    try {
      try {
        _saved = await EvaluationCredentials.load();
      } catch (_) {
        // A storage failure still permits a new manual login.
      }
      if (!mounted) return;
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          return uri != null && StudentEvaluationPortal.allows(uri)
              ? NavigationDecision.navigate
              : NavigationDecision.prevent;
        },
        onPageStarted: (_) {
          if (!mounted) return;
          _poll?.cancel();
          _watchLoad();
          _pageRevision++;
          setState(() {
            _form = null;
            _peer = const {};
            _screen = 'loading';
          });
        },
        onPageFinished: (_) {
          if (!mounted || _screen == 'error') return;
          _slowTimer?.cancel();
          setState(() {
            _screen = 'unknown';
            _slow = false;
          });
          unawaited(_refresh());
          _scheduleRead();
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _connectionFailed();
        },
      ));
      await web.platform.setOnJavaScriptAlertDialog(
        (request) async {
          if (_isPortalUrl(request.url)) {
            await _portalDialog(request.message, confirmation: false);
          }
        },
      );
      await web.platform.setOnJavaScriptConfirmDialog(
        (request) async =>
            _isPortalUrl(request.url) &&
            await _portalDialog(request.message, confirmation: true),
      );
      if (!mounted) return;
      setState(() => _web = web);
      // Older ASP.NET pages can replace the contents through AJAX without a
      // navigation callback. Reading the DOM does not make another request.
      await _goHome(kind: widget.initialRole);
    } catch (_) {
      _connectionFailed();
    }
  }

  bool _isPortalUrl(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    return uri != null && StudentEvaluationPortal.allows(uri);
  }

  Future<Map<String, dynamic>> _command(String action, [Object? data]) async {
    final web = _web;
    final revision = _pageRevision;
    if (!mounted ||
        web == null ||
        !_isPortalUrl(
            await web.currentUrl().timeout(const Duration(seconds: 5))) ||
        revision != _pageRevision ||
        !mounted) {
      return const {};
    }
    final response = await web
        .runJavaScriptReturningResult(
          StudentEvaluationPortal.command(action, data),
        )
        .timeout(const Duration(seconds: 10));
    return StudentEvaluationPortal.decode(response);
  }

  Future<void> _refresh() async {
    if (!mounted ||
        !_foreground ||
        ModalRoute.of(context)?.isCurrent == false ||
        _reading ||
        _saving ||
        _screen == 'loading' ||
        _screen == 'error') {
      return;
    }
    _reading = true;
    final revision = _pageRevision;
    try {
      final response = await _command('read');
      if (!mounted || !_foreground || revision != _pageRevision || _saving) {
        return;
      }
      final screen = response['page'] as String? ?? 'unknown';
      final form = screen == 'form'
          ? EvaluationForm.fromJson(response['form'] as Map<String, dynamic>)
          : null;
      if (_screen != screen ||
          _form?.signature != form?.signature ||
          _peer['signature'] != response['signature']) {
        setState(() {
          _peer = screen == 'peerGrid' ? response : const {};
          if (form != null && form.signature != _submitted) _submitted = null;
          _screen = screen;
          _form = form;
        });
      }
      if (screen == 'login') {
        if (response['rejected'] == true && _credentialsRevision != revision) {
          _verifying = null;
          _autoFilled = true;
        }
        final saved = _saved;
        if (!_autoFilled && saved != null) {
          _autoFilled = true;
          await _fillLogin(saved);
        }
        if (mounted &&
            revision == _pageRevision &&
            _captchaRevision != revision) {
          _captchaRevision = revision;
          unawaited(_recognizeCaptcha());
        }
        return;
      }
      if (screen == 'form' || screen == 'menu' || screen == 'notice') {
        final verified =
            _loginStamp != null && _loginStamp == response['authenticatedStamp']
                ? _verifying
                : null;
        _verifying = null;
        _loginStamp = null;
        if (verified != null) {
          try {
            await verified.save();
            if (mounted) setState(() => _saved = verified);
          } catch (_) {
            _message('已登录，账号保存失败');
          }
        }
      }
      if (!mounted || revision != _pageRevision || !_foreground) return;
      if (widget.peers && screen == 'menu' && !_triedPeer) {
        _triedPeer = true;
        if ((await _command('peer'))['ok'] != true) {
          _message('未找到互评入口，请在奥蓝查看本学期开放的任务');
        }
      }
      final kind = _pendingRole;
      if (screen == 'menu' && kind != null) {
        _pendingRole = null;
        if ((await _command('open', kind.name))['ok'] != true) {
          _message('请在奥蓝的「学工测评」中打开所需测评');
        }
      }
    } catch (_) {
      // During a postback the document can disappear before JS returns.
    } finally {
      _reading = false;
    }
  }

  Future<void> _goHome({StudentEvaluationKind? kind}) async {
    final web = _web;
    if (web == null || !mounted) return;
    _poll?.cancel();
    _watchLoad();
    _triedPeer = false;
    _pageRevision++;
    setState(() {
      _pendingRole = kind;
      _screen = 'loading';
      _form = null;
      _submitted = null;
    });
    try {
      await web.loadRequest(StudentEvaluationPortal.home);
    } catch (_) {
      _connectionFailed();
    }
  }

  void _selectRole(StudentEvaluationKind kind) {
    if (_screen == 'login' || _screen == 'menu') {
      _pendingRole = kind;
      unawaited(_refresh());
    } else {
      unawaited(_goHome(kind: kind));
    }
  }

  void _connectionFailed() {
    if (!mounted) return;
    _poll?.cancel();
    _slowTimer?.cancel();
    setState(() {
      _screen = 'error';
      _form = null;
    });
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(S.tr(text))));
    }
  }

  Future<bool> _portalDialog(String message,
      {required bool confirmation}) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    final revision = _pageRevision;
    final answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => EntryDialog(
        title: S.tr('奥蓝提示'),
        action: S.tr(confirmation ? '确定' : '我知道了'),
        onSave: () => Navigator.of(dialog).pop(true),
        children: [Text(message)],
      ),
    );
    if (!mounted || revision != _pageRevision || !_foreground) return false;
    if (confirmation && answer != true && _submitted != null && _saving) {
      setState(() => _submitted = null);
    }
    return answer == true;
  }

  Future<bool> _fillLogin(EvaluationCredentials credentials,
      {String? stamp}) async {
    try {
      final response = await _command('login', {
        'account': credentials.account,
        'password': credentials.password,
        'stamp': stamp,
      });
      return response['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _recognizeCaptcha({bool showFeedback = false}) async {
    if (_recognizingCaptcha || _screen != 'login' || !mounted) return;
    final revision = _pageRevision;
    setState(() => _recognizingCaptcha = true);
    var message = '未能识别验证码，请手动输入';
    try {
      final challenge = await _command('captchaImage');
      if (challenge['state'] == 'occupied') {
        message = '验证码已有内容，请核对后登录';
      }
      final png = challenge['png'];
      if (png is String && png.length <= 16000) {
        final code = AolanCaptchaSolver.solve(base64Decode(png));
        if (code != null && mounted && revision == _pageRevision) {
          final filled =
              await _command('fillCaptcha', {'png': png, 'code': code});
          if (filled['state'] == 'filled') {
            message = '验证码已回填，请核对后登录';
          }
        }
      }
    } catch (_) {
      // A navigation, expired image or uncertain match leaves manual entry available.
    } finally {
      if (mounted) {
        setState(() => _recognizingCaptcha = false);
        if (showFeedback && revision == _pageRevision) _message(message);
      }
    }
  }

  Future<void> _enterCredentials() async {
    final credentials = await showDialog<EvaluationCredentials>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EvaluationLoginDialog(account: _saved?.account),
    );
    if (credentials == null || !mounted) return;
    final revision = _pageRevision;
    final stamp = DateTime.now().microsecondsSinceEpoch.toString();
    if (!await _fillLogin(credentials, stamp: stamp) ||
        !mounted ||
        revision != _pageRevision) {
      _message('奥蓝登录页已变化，请刷新后重试');
      return;
    }
    _autoFilled = true;
    _verifying = credentials;
    _loginStamp = stamp;
    _credentialsRevision = revision;
    _message('请核对验证码，再点击登录');
  }

  Future<void> _forget() async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => EntryDialog(
        title: S.tr('清除奥蓝账号'),
        action: S.tr('清除'),
        onSave: () => Navigator.of(dialog).pop(true),
        children: [Text(S.tr('清除本机保存的账号和密码。网页会话由奥蓝管理。'))],
      ),
    );
    if (confirmed != true || !mounted) return;
    _verifying = null;
    try {
      await EvaluationCredentials.forget();
      if (!mounted) return;
      setState(() => _saved = null);
      if (_screen == 'login') await _goHome(kind: _pendingRole);
    } catch (_) {
      _message('清除失败，请重试');
    }
  }

  Future<void> _acceptNotice() async {
    try {
      if ((await _command('next'))['ok'] == true) {
        await _refresh();
        return;
      }
    } catch (_) {
      // The source page can still be used when its layout changes.
    }
    _message('请点击奥蓝网页中的「下一步」');
  }

  Future<void> _review() async {
    if (_reviewing || _saving || _submitted != null) return;
    _reviewing = true;
    final revision = _pageRevision;
    try {
      final page = await _command('read');
      if (!mounted) return;
      if (revision != _pageRevision) return;
      final snapshot = page['form'];
      if (snapshot is! Map<String, dynamic>) {
        _message('未识别到完整评分表，请等待评分项加载后重试');
        return;
      }
      final form = EvaluationForm.fromJson(snapshot);
      final scores = await showDialog<List<int>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _EvaluationReviewDialog(form: form),
      );
      if (!mounted || scores == null) return;
      if (revision != _pageRevision || !_foreground) {
        _message('奥蓝页面已变化，请重新核对评分表');
        return;
      }
      setState(() => _saving = true);
      final data = {
        'signature': form.signature,
        'scores': scores,
        'previous': [for (final c in form.criteria) c.current]
      };
      final applied = await _command('apply', data);
      if (!mounted) return;
      if (revision != _pageRevision || !_foreground || applied['ok'] != true) {
        _message('填写未确认，请检查奥蓝表单');
        return;
      }
      if (!form.canSubmit || applied['canSubmit'] != true) {
        _message('分数已填入，请在奥蓝核对对象、学期和总分后手动保存');
        return;
      }
      // Mark before clicking. A postback/timeout cannot trigger a second POST.
      setState(() => _submitted = form.signature);
      if ((await _command('submit', data))['ok'] == true) {
        _message('已发起保存，请查看奥蓝网页的结果');
      } else {
        _message('提交状态未确认，请查看奥蓝网页');
      }
    } catch (_) {
      _message('操作未确认，请检查奥蓝网页');
    } finally {
      _reviewing = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _peerPanel() {
    final grid = _peer;
    final filled = grid['filled'] == true;
    return Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Text(switch (_screen) {
            'peerGrid' =>
              "${grid['term']} · ${grid['count']} 人 · 每人 ${grid['total']} 分",
            'peerNotice' => '请先阅读学校的互评说明。',
            'peerBlocked' => '未找到可编辑的互评表，请核对学期和开放时间。',
            _ => '进入奥蓝同学互评后，可按每项上限一键填分。',
          }),
          if (_screen == 'peerNotice')
            TextButton(
                onPressed: _saving ? null : () => _handlePeer(true),
                child: const Text('已阅读，进入互评')),
          if (_screen == 'peerGrid')
            if (filled)
              const Text('已填满分，请核对后点网页「保存记录」')
            else
              FilledButton(
                  onPressed: _saving ? null : () => _handlePeer(false),
                  child: const Text('一键满分')),
        ]));
  }

  Future<void> _handlePeer(bool notice) async {
    if (_saving) return;
    final grid = _peer;
    final revision = _pageRevision;
    setState(() => _saving = true);
    try {
      if (!notice &&
          await showDialog<bool>(
                  context: context,
                  builder: (c) => EntryDialog(
                          title: '同学互评 · 一键满分',
                          action: '填入满分',
                          onSave: () => Navigator.pop(c, true),
                          children: [
                            Text(
                                "将本页 ${grid['count']} 位同学的各项分数改为满分，每人 ${grid['total']} 分。会覆盖本页已填内容，确认后仍需在奥蓝手动保存。")
                          ])) !=
              true) {
        return;
      }
      if (!mounted) return;
      if (revision != _pageRevision || !_foreground) {
        _message('互评页面已变化，请重新核对名单');
        return;
      }
      final result =
          await _command(notice ? 'peerNext' : 'peerMax', grid['signature']);
      if (result['ok'] != true) _message('互评页面已变化，请核对后再试');
    } catch (_) {
      _message('操作未完成，请在奥蓝核对');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        unawaited(_refresh());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _slowTimer?.cancel();
    _verifying = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final web = _web;
    return StyledPageScaffold(
      appBar: AppBar(
        centerTitle: true,
        scrolledUnderElevation: 0,
        backgroundColor: context.styledBarColor,
        title: Text(S.tr(widget.peers ? '同学互评' : '奥蓝测评')),
        actions: [
          if (_saved != null)
            IconButton(
              tooltip: S.tr('清除奥蓝账号'),
              onPressed: _saving ? null : _forget,
              icon: const Icon(Icons.manage_accounts_outlined),
            ),
          if (_supported)
            IconButton(
              tooltip: S.tr('返回奥蓝首页'),
              onPressed: _saving || _screen == 'loading' ? null : _goHome,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: !_supported
          ? Center(child: Text(S.tr('请在手机 App 中使用一键教评')))
          : SafeArea(
              child: Column(
                children: [
                  if (widget.peers)
                    _peerPanel()
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTheme.gapLg,
                        vertical: AppTheme.gapSm,
                      ),
                      child: Wrap(
                        spacing: AppTheme.gapSm,
                        runSpacing: AppTheme.gapXs,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final kind in StudentEvaluationKind.values)
                            OutlinedButton(
                              onPressed: _saving || _screen == 'loading'
                                  ? null
                                  : () => _selectRole(kind),
                              child: Text(S.tr(kind.label)),
                            ),
                        ],
                      ),
                    ),
                  if (_screen == 'login')
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppTheme.gapSm,
                      children: [
                        TextButton.icon(
                          onPressed: _enterCredentials,
                          icon: const Icon(Icons.login_rounded),
                          label: Text(S.tr('填写并保存奥蓝账号')),
                        ),
                        TextButton(
                          onPressed: _recognizingCaptcha
                              ? null
                              : () => _recognizeCaptcha(showFeedback: true),
                          child: Text(S.tr('识别验证码')),
                        ),
                      ],
                    ),
                  if (_screen == 'notice')
                    TextButton(
                      onPressed: _acceptNotice,
                      child: Text(S.tr('已阅读说明，进入测评')),
                    ),
                  if (_screen == 'unknown' && !widget.peers)
                    Padding(
                      padding: const EdgeInsets.all(AppTheme.gapSm),
                      child: Text(S.tr('打开评分表后，可点击下方按钮重新识别')),
                    ),
                  if (_slow && _screen == 'loading' && !_saving && web != null)
                    TextButton.icon(
                        onPressed: () =>
                            _goHome(kind: _pendingRole ?? widget.initialRole),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('奥蓝加载较慢，点此重新连接')),
                  if (_screen == 'loading' || _saving)
                    const LinearProgressIndicator(),
                  Expanded(
                    child: Stack(
                      children: [
                        if (web != null)
                          Positioned.fill(
                            child: AbsorbPointer(
                              absorbing: _saving,
                              child: WebViewWidget(controller: web),
                            ),
                          ),
                        if (_screen == 'error')
                          Positioned.fill(
                            child: ColoredBox(
                              color: context.scaffoldColor,
                              child: Center(
                                child: TextButton(
                                  onPressed: web == null
                                      ? _initialize
                                      : () => _goHome(
                                          kind: _pendingRole ??
                                              widget.initialRole),
                                  child: Text(S.tr('无法打开奥蓝，点击重试')),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!widget.peers &&
                      (form != null ||
                          _submitted != null ||
                          _screen == 'unknown'))
                    Padding(
                      padding: const EdgeInsets.all(AppTheme.gapMd),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed:
                              _saving || _submitted != null ? null : _review,
                          child: Text(S.tr(_submitted != null
                              ? '请查看奥蓝保存结果'
                              : form == null
                                  ? '重新识别评分表'
                                  : '一键填分')),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _EvaluationLoginDialog extends StatefulWidget {
  const _EvaluationLoginDialog({this.account});
  final String? account;

  @override
  State<_EvaluationLoginDialog> createState() => _EvaluationLoginDialogState();
}

class _EvaluationLoginDialogState extends State<_EvaluationLoginDialog> {
  late final _account = TextEditingController(text: widget.account);
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EntryDialog(
        title: S.tr('奥蓝账号'),
        action: S.tr('填入登录页'),
        error: _error,
        onSave: () {
          final account = _account.text.trim();
          final password = _password.text;
          if (account.isEmpty || password.isEmpty) {
            setState(() => _error = S.tr('请输入奥蓝账号和密码'));
            return;
          }
          Navigator.of(context).pop(EvaluationCredentials(account, password));
        },
        children: [
          Text(S.tr('使用独立的奥蓝账号。登录通过后在本机加密保存。')),
          const SizedBox(height: AppTheme.gapMd),
          TextField(
            controller: _account,
            keyboardType: TextInputType.number,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: EntryDialog.field(context, S.tr('奥蓝学号')),
          ),
          const SizedBox(height: AppTheme.gapSm),
          TextField(
            controller: _password,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: EntryDialog.field(context, S.tr('奥蓝密码')),
          ),
        ],
      );
}

class _EvaluationReviewDialog extends StatefulWidget {
  const _EvaluationReviewDialog({required this.form});
  final EvaluationForm form;

  @override
  State<_EvaluationReviewDialog> createState() =>
      _EvaluationReviewDialogState();
}

class _EvaluationReviewDialogState extends State<_EvaluationReviewDialog> {
  final _totalInput = TextEditingController();
  int? _total;
  bool _showOriginal = false;
  bool _showError = false;

  @override
  void dispose() {
    _totalInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;
    final maximum = form.maximum;
    final total = _total;
    final scores =
        total != null && total <= maximum ? form.distribute(total) : null;
    return EntryDialog(
      pinActionAboveKeyboard: true,
      title: S.tr(form.kind.label),
      action: S.tr(form.canSubmit ? '确认并提交' : '仅填入网页'),
      error: _showError && scores == null
          ? S.trArgs('请输入 0–{max} 的整数总分', {'max': maximum})
          : null,
      onSave: () {
        if (scores == null) {
          setState(() => _showError = true);
        } else {
          Navigator.of(context).pop(scores);
        }
      },
      children: [
        Text('${form.target} · ${form.term}',
            style: const TextStyle(
                fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
        const SizedBox(height: AppTheme.gapSm),
        Text(S.tr(form.canSubmit
            ? '输入你的总评分，按各项满分比例分配。请核对分项后提交。'
            : '仅按总分填入各项。请在奥蓝网页核对测评对象、学期和总分后手动保存。')),
        const SizedBox(height: AppTheme.gapMd),
        if (form.criteria.any((item) => item.current != null))
          const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('网页上已有分数，确认后会替换本表的各项评分。')),
        Wrap(spacing: 8, runSpacing: 4, children: [
          ActionChip(
              label: Text('满分 $maximum'),
              onPressed: () => setState(() {
                    _totalInput.text = maximum.toString();
                    _total = maximum;
                  })),
          if (form.criteria.every((item) => item.current != null))
            ActionChip(
                label: const Text('查看原评分'),
                onPressed: () => setState(() => _showOriginal = !_showOriginal))
        ]),
        if (_showOriginal)
          for (final row in form.criteria)
            ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(row.title),
                trailing: Text('${row.current} / ${row.max}')),
        const SizedBox(height: 8),
        TextFormField(
          controller: _totalInput,
          onChanged: (value) => setState(() => _total = int.tryParse(value)),
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4)
          ],
          decoration: EntryDialog.field(
            context,
            S.trArgs('总分（0–{max}）', {'max': maximum}),
            icon: Icons.score_outlined,
          ),
        ),
        if (scores != null) ...[
          const SizedBox(height: AppTheme.gapMd),
          for (var i = 0; i < scores.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppTheme.gapXs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(form.criteria[i].title)),
                  const SizedBox(width: AppTheme.gapMd),
                  Text('${scores[i]} / ${form.criteria[i].max}'),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
