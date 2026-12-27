part of '../cainiao_page.dart';

/// 普通页与全屏共用同一个码、一个倒计时和一次换码请求。
/// 每秒只通知倒计时。失败后没有有效码，也没有自动重试定时器。
class _PickupIdController extends ChangeNotifier {
  _PickupIdController(
      {required this.fetch, required this.expire, required this.messageOf});

  final Future<String> Function() fetch;
  final Future<void> Function() expire;
  final String Function(CainiaoException error) messageOf;
  final seconds = ValueNotifier<int>(0);

  Timer? _timer;
  CainiaoIdentity? _identity;
  int _generation = 0;
  bool _visible = false;
  bool _foreground = true;
  bool loading = false;
  String? error;

  CainiaoIdentity? get identity =>
      _foreground && _identity?.expired == false ? _identity : null;

  void setVisible(bool value) {
    if (_visible == value) return;
    _visible = value;
    _resume();
  }

  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    _resume();
    notifyListeners();
  }

  void _resume() {
    _timer?.cancel();
    if (!_visible || !_foreground || loading || error != null) return;
    if (identity == null) {
      unawaited(refresh());
    } else {
      _startTimer();
    }
  }

  int _secondsLeft(CainiaoIdentity id) =>
      ((id.remaining.inMilliseconds + 999) ~/ 1000)
          .clamp(0, CainiaoIdentity.ttl.inSeconds);

  void _startTimer() {
    _timer?.cancel();
    final id = identity;
    if (!_visible || id == null) return;
    final initial = _secondsLeft(id);
    seconds.value = initial;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // 设备时间被调整时也不能延长码的有效期。
      final left = min(_secondsLeft(id), initial - timer.tick);
      if (left <= 0) {
        timer.cancel();
        unawaited(refresh());
      } else {
        seconds.value = left;
      }
    });
  }

  Future<void> refresh() async {
    if (loading || !_visible || !_foreground) return;
    _timer?.cancel();
    _identity = null;
    error = null;
    loading = true;
    notifyListeners();
    final generation = _generation;
    final requested = DateTime.now();
    try {
      final code = await fetch();
      if (generation != _generation) return;
      final id = CainiaoIdentity(code: code, fetchedAt: requested);
      if (id.expired) {
        error = '身份码已过期，请重试';
      } else {
        _identity = id;
        _startTimer();
      }
    } on CainiaoException catch (e) {
      if (generation != _generation) return;
      if (e.needsLogin) {
        await expire();
        return;
      }
      error = messageOf(e);
    } catch (_) {
      if (generation == _generation) error = '网络连接失败，请稍后重试';
    } finally {
      if (generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void reset() {
    _generation++;
    _timer?.cancel();
    _visible = false;
    _identity = null;
    error = null;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    seconds.dispose();
    super.dispose();
  }
}

class _IdentityPanel extends StatelessWidget {
  const _IdentityPanel(
      {required this.codes,
      required this.barcode,
      required this.onModeChanged,
      required this.onOpen});
  final _PickupIdController codes;
  final bool barcode;
  final ValueChanged<bool> onModeChanged;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        AppCard(
          radius: AppTheme.radiusLg,
          padding: const EdgeInsets.all(20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const DeerArt(EmptyArtVariant.identity, size: 62, scenery: false),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(S.tr('身份码'),
                        style: TextStyle(
                            fontSize: AppTheme.fontHeading,
                            fontWeight: FontWeight.w700,
                            color: context.textPrimary)),
                    const SizedBox(height: 3),
                    Text(S.tr('轻点放大，向驿站出示'),
                        style: TextStyle(
                            fontSize: AppTheme.fontSmall,
                            color: context.textSecondary)),
                  ])),
            ]),
            const SizedBox(height: 16),
            _ModeSwitch(barcodeMode: barcode, onChanged: onModeChanged),
            const SizedBox(height: 14),
            _IdentityBody(codes: codes, barcode: barcode, onOpen: onOpen),
          ]),
        ),
        const SizedBox(height: 12),
        Text(S.tr('身份码和包裹数据只读取你本人名下，淘宝登录态仅保存在本机。'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: AppTheme.fontCaption, color: context.textTertiary)),
      ],
    );
  }
}

class _IdentityBody extends StatelessWidget {
  const _IdentityBody(
      {required this.codes, required this.barcode, this.onOpen});
  final _PickupIdController codes;
  final bool barcode;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final full = onOpen == null;
    return ListenableBuilder(
        listenable: codes,
        builder: (context, _) {
          final id = codes.identity;
          if (id == null) {
            return Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (codes.loading)
                      const CircularProgressIndicator(strokeWidth: 2)
                    else if (codes.error != null) ...[
                      const DeerArt(EmptyArtVariant.offline, size: 88),
                      const SizedBox(height: 12),
                      Text(S.tr(codes.error!),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color:
                                  full ? Colors.black87 : context.textSecondary,
                              fontSize: AppTheme.fontBody)),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: codes.refresh, child: Text(S.tr('重试'))),
                    ],
                  ],
                ));
          }
          return Column(mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              onTap: onOpen,
              child: Container(
                padding: EdgeInsets.all(full ? 16 : 12),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16)),
                child: _IdentityCode(
                    code: id.code,
                    barcode: barcode,
                    width: full ? 300 : 240,
                    qrSize: full ? 260 : 200,
                    barcodeHeight: full ? 130 : 96),
              ),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<int>(
              valueListenable: codes.seconds,
              builder: (context, left, _) =>
                  Column(mainAxisSize: MainAxisSize.min, children: [
                if (!full) ...[
                  ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                          value: left / CainiaoIdentity.ttl.inSeconds,
                          minHeight: 4,
                          backgroundColor: context.borderColor,
                          color: left < 43
                              ? context.warningColor
                              : context.actionColor)),
                  const SizedBox(height: 6),
                ],
                Text(
                    S.trArgs('{m}:{s} 后自动刷新', {
                      'm': left ~/ 60,
                      's': (left % 60).toString().padLeft(2, '0')
                    }),
                    style: TextStyle(
                        fontSize: AppTheme.fontCaption,
                        color: full ? Colors.black54 : context.textSecondary)),
              ]),
            ),
            if (!full) ...[
              const SizedBox(height: 10),
              SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: codes.refresh,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(S.tr('立即换码')),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                            borderRadius: AppTheme.radiusMdAll)),
                  )),
            ],
          ]);
        });
  }
}

/// 条码 / 二维码切换。
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.barcodeMode, required this.onChanged});

  final bool barcodeMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.actionColor.withValues(alpha: .075),
        borderRadius: AppTheme.radiusMdAll,
      ),
      child: Row(children: [
        Expanded(
            child: _TabButton(
                label: S.tr('条形码'),
                icon: Icons.view_week_outlined,
                active: barcodeMode,
                onTap: () => onChanged(true))),
        Expanded(
            child: _TabButton(
                label: S.tr('二维码'),
                icon: Icons.qr_code_rounded,
                active: !barcodeMode,
                onTap: () => onChanged(false))),
      ]),
    );
  }
}

/// 身份码展示：默认 Code 128 条形码，也可切回二维码。
class _IdentityCode extends StatelessWidget {
  const _IdentityCode({
    required this.code,
    required this.barcode,
    required this.width,
    required this.qrSize,
    required this.barcodeHeight,
  });

  final String code;
  final bool barcode;
  final double width;
  final double qrSize;
  final double barcodeHeight;

  @override
  Widget build(BuildContext context) {
    if (!barcode) {
      return QrImageView(
        data: code,
        version: QrVersions.auto,
        size: qrSize,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Colors.black,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Colors.black,
        ),
      );
    }
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Code128View(
            data: code,
            height: barcodeHeight,
            color: Colors.black,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                code,
                style: const TextStyle(
                  fontSize: 13,
                  letterSpacing: 1.5,
                  color: Colors.black87,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullIdentityPage extends StatefulWidget {
  const _FullIdentityPage(
      {required this.codes, required this.meta, required this.barcode});
  final _PickupIdController codes;
  final Map<String, String> meta;
  final bool barcode;

  @override
  State<_FullIdentityPage> createState() => _FullIdentityPageState();
}

class _FullIdentityPageState extends State<_FullIdentityPage> {
  static const _channel = MethodChannel('wxxy/cainiao_screen');
  final _start = CainiaoStore.epoch;
  bool _keepingOn = false;

  @override
  void initState() {
    super.initState();
    widget.codes.addListener(_syncScreen);
    _syncScreen();
  }

  @override
  void dispose() {
    widget.codes.removeListener(_syncScreen);
    _setKeepOn(false);
    super.dispose();
  }

  void _syncScreen() {
    final active = _start == CainiaoStore.epoch;
    _setKeepOn(active && widget.codes.identity != null);
    if (!active && mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _setKeepOn(bool on) async {
    if (_keepingOn == on) return;
    _keepingOn = on;
    try {
      await _channel.invokeMethod('keepOn', on);
    } catch (_) {
      // 部分系统没有这条通道。
    }
  }

  @override
  Widget build(BuildContext context) {
    final tail = widget.meta['mobileTail'] ?? '';
    final nick = widget.meta['nick'] ?? '';
    final who = [
      if (nick.isNotEmpty) nick,
      if (tail.isNotEmpty) S.trArgs('尾号 {t}', {'t': tail}),
    ].join(' · ');
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: true,
        title: Text(S.tr('身份码')),
      ),
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _IdentityBody(codes: widget.codes, barcode: widget.barcode),
          if (who.isNotEmpty) ...[
            const SizedBox(height: 8),
            ListenableBuilder(
                listenable: widget.codes,
                builder: (context, _) => widget.codes.identity == null
                    ? const SizedBox.shrink()
                    : Text(who,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.black54))),
          ],
        ]),
      ))),
    );
  }
}
