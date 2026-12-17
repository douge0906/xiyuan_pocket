import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/app_locale.dart';
import '../../services/campus/aolan_captcha_solver.dart';
import '../../services/student_evaluation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/entry_dialog.dart';
import '../../widgets/app_card.dart';

class StudentEvaluationPage extends StatefulWidget {
  const StudentEvaluationPage({super.key});

  @override
  State<StudentEvaluationPage> createState() => _StudentEvaluationPageState();
}

class _StudentEvaluationPageState extends State<StudentEvaluationPage> {
  WebViewController? _web;
  Timer? _poll;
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
  bool _reviewing = false;
  bool _saving = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supported) unawaited(_initialize());
  }

  Future<void> _initialize() async {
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
          _pageRevision++;
          if (mounted) {
            setState(() {
              _form = null;
              _screen = 'loading';
            });
          }
        },
        onPageFinished: (_) {
          if (!mounted || _screen == 'error') return;
          setState(() => _screen = 'unknown');
          unawaited(_refresh());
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
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
      await _goHome();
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
    if (web == null || !_isPortalUrl(await web.currentUrl())) return const {};
    final response = await web.runJavaScriptReturningResult(
      StudentEvaluationPortal.command(action, data),
    );
    return StudentEvaluationPortal.decode(response);
  }

  Future<void> _refresh() async {
    if (!mounted ||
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
      if (!mounted || revision != _pageRevision || _saving) return;
      final screen = response['page'] as String? ?? 'unknown';
      final form = screen == 'form'
          ? EvaluationForm.fromJson(response['form'] as Map<String, dynamic>)
          : null;
      if (_screen != screen || _form?.signature != form?.signature) {
        setState(() {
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
    if (web == null) return;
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
    try {
      final page = await _command('read');
      if (!mounted) return;
      final snapshot = page['form'];
      if (snapshot is! Map<String, dynamic>) {
        _message('表单已变化，请重新打开测评');
        return;
      }
      final form = EvaluationForm.fromJson(snapshot);
      final scores = await showDialog<List<int>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _EvaluationReviewDialog(form: form),
      );
      if (!mounted || scores == null) return;
      setState(() => _saving = true);
      final data = {'signature': form.signature, 'scores': scores};
      if ((await _command('apply', data))['ok'] != true || !mounted) {
        _message('填写未确认，请检查奥蓝表单');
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

  static final _coursePortal = Uri.parse(
      'https://webvpn.cwxu.edu.cn/https/77726476706e69737468656265737421faef5b90252a265369109ce29d51367b7068/xssy/');

  Future<void> _openPortal(Uri url) async {
    try {
      if (await launchUrl(url, webOnlyWindowName: '_blank')) return;
    } catch (_) {}
    if (mounted) _message('浏览器未打开新窗口，请点复制链接后在浏览器访问');
  }

  Widget _portalCard(
      IconData icon, String title, String note, Uri url, String button) {
    return AppCard(
        radius: AppTheme.radiusLg,
        margin: const EdgeInsets.only(bottom: AppTheme.gapMd),
        child: Padding(
            padding: const EdgeInsets.all(AppTheme.gapLg),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Icon(icon, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(S.tr(title),
                            style: Theme.of(context).textTheme.titleMedium))
                  ]),
                  const SizedBox(height: 8),
                  Text(S.tr(note),
                      style: TextStyle(color: context.textSecondary)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                        child: FilledButton.icon(
                            onPressed: () => _openPortal(url),
                            icon:
                                const Icon(Icons.open_in_new_rounded, size: 18),
                            label: Text(S.tr(button)))),
                    IconButton(
                        tooltip: S.tr('复制链接'),
                        onPressed: () async {
                          try {
                            await Clipboard.setData(
                                ClipboardData(text: url.toString()));
                            _message('已复制学校链接');
                          } catch (_) {
                            if (!mounted) return;
                            await showDialog<void>(
                                context: context,
                                builder: (c) => EntryDialog(
                                        title: S.tr('复制链接'),
                                        action: S.tr('关闭'),
                                        onSave: () => Navigator.pop(c),
                                        children: [
                                          SelectableText(url.toString())
                                        ]));
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 20))
                  ])
                ])));
  }

  Widget _browserPortal() => SafeArea(
          child: ListView(
              padding: const EdgeInsets.all(AppTheme.gapLg),
              children: [
            _portalCard(
                Icons.school_outlined,
                '课程评价',
                '通过校园 VPN 登录教学质量保障系统。在学生首页选择当前任务，先排名，再逐门评价。',
                _coursePortal,
                '打开课程评价'),
            _portalCard(
                Icons.groups_outlined,
                '奥蓝学工测评',
                '使用奥蓝账号登录。进入学工测评选择班主任或辅导员，或在本学期的同学互评中填写。',
                StudentEvaluationPortal.home,
                '打开奥蓝测评网站'),
            Text(S.tr('网页版在学校原站填写和提交。若未打开新窗口，可复制链接到浏览器访问。'),
                style: TextStyle(color: context.textSecondary))
          ]));

  @override
  void dispose() {
    _poll?.cancel();
    _verifying = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final web = _web;
    return Scaffold(
      appBar: AppBar(
        title: Text(S.tr('一键教评')),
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
          ? _browserPortal()
          : SafeArea(
              child: Column(
                children: [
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
                  if (_screen == 'unknown')
                    Padding(
                      padding: const EdgeInsets.all(AppTheme.gapSm),
                      child: Text(S.tr('请按奥蓝网页继续，识别评分表后可一键填分')),
                    ),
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
                                  onPressed:
                                      web == null ? _initialize : _goHome,
                                  child: Text(S.tr('无法打开奥蓝，点击重试')),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (form != null || _submitted != null)
                    Padding(
                      padding: const EdgeInsets.all(AppTheme.gapMd),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed:
                              _saving || _submitted != null ? null : _review,
                          child: Text(
                              S.tr(_submitted == null ? '一键填分' : '请查看奥蓝保存结果')),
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
  int? _total;
  bool _showError = false;

  @override
  Widget build(BuildContext context) {
    final form = widget.form;
    final maximum = form.maximum;
    final total = _total;
    final scores =
        total != null && total <= maximum ? form.distribute(total) : null;
    return EntryDialog(
      title: S.tr(form.kind.label),
      action: S.tr('确认并提交'),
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
        Text(S.tr('输入你的总评分，按各项满分比例分配。请核对分项后提交。')),
        const SizedBox(height: AppTheme.gapMd),
        TextField(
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
