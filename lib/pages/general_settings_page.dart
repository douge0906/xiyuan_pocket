import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/app_cache.dart';
import '../services/haptics.dart';
import '../services/storage_service.dart';
import '../services/ui_prefs.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_rows.dart';
import '../widgets/style_chrome.dart';
import 'layout_management_page.dart';

/// 通用偏好与本机数据。
class GeneralSettingsPage extends StatefulWidget {
  const GeneralSettingsPage({super.key, this.onClearData});

  final Future<void> Function()? onClearData;

  @override
  State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
  /// 点选动效档位时自动预览。
  bool _previewAtEnd = false;

  bool _working = false;
  HapticCapability? _support;
  int? _cacheBytes;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
    Haptics.capability().then((value) {
      if (mounted) setState(() => _support = value);
    });
  }

  Future<void> _refreshStatus() async {
    try {
      final size = await AppCache.sizeBytes();
      if (mounted) setState(() => _cacheBytes = size);
    } catch (_) {
      // 读取失败不阻止用户继续设置。
    }
  }

  Future<void> _selectLanguage() async {
    final language = await chooseSetting<AppLanguage>(
      context,
      title: S.t('set_language'),
      current: AppLocale.current,
      options: [for (final lang in AppLanguage.values) (lang, lang.label)],
    );
    if (language == null || language == AppLocale.current || !mounted) return;
    await AppLocale.setLanguage(language);
    if (mounted) setState(() {});
  }

  String get _fontLabel {
    for (final f in UiPrefs.fontChoices) {
      if (f.$1 == UiPrefs.fontFamily) return S.tr(f.$2);
    }
    return S.tr('系统默认');
  }

  Future<void> _selectFont() async {
    final family = await chooseSetting<String>(
      context,
      title: S.t('set_font'),
      current: UiPrefs.fontFamily,
      options: [
        for (final (name, label) in UiPrefs.fontChoices) (name, S.tr(label))
      ],
    );
    if (family == null || family == UiPrefs.fontFamily || !mounted) return;
    setState(() => UiPrefs.setFontFamily(family));
    await StorageService.saveUiFontFamily(family);
  }

  /// 字号：连续滑杆 + 真实的三层文字预览。
  ///
  /// 以前是 `-_18_+` 步进器，用户看不出 18 和 24 的差别；滑杆 + 预览
  /// 才能当场判断「这个大小我读起来累不累」。
  Widget _fontSizeRow() {
    final scale = UiPrefs.textScale;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.format_size_rounded,
                  size: 20, color: context.settingsAccent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  S.t('set_font_size'),
                  style: TextStyle(
                      fontSize: AppTheme.fontBody, color: context.textPrimary),
                ),
              ),
              Text(
                '${(scale * 100).round()}%',
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textTertiary),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              activeTrackColor: context.settingsAccent,
              inactiveTrackColor: context.borderColor,
              thumbColor: context.settingsAccent,
              overlayColor: context.settingsAccent.withValues(alpha: 0.12),
              thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 7, elevation: 0),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 13),
            ),
            child: Slider(
              value: scale.clamp(UiPrefs.minTextScale, UiPrefs.maxTextScale),
              min: UiPrefs.minTextScale,
              max: UiPrefs.maxTextScale,
              divisions: 23,
              label: '${(scale * 100).round()}%',
              onChanged: (v) => setState(() => UiPrefs.setTextScale(v)),
              onChangeEnd: (v) async {
                await StorageService.saveUiTextScale(v);
              },
            ),
          ),
          Row(
            children: [
              Text(S.t('small'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
              const Spacer(),
              Text(S.t('standard'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
              const Spacer(),
              Text(S.t('large'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.surfaceColor,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.tr('高等数学'),
                  style: TextStyle(
                      fontSize: AppTheme.fontTitle,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  S.tr('周一 08:00 · 教 3-201'),
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  S.tr('辅助文字：考试还有 5 天'),
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: !_working,
        child: Scaffold(
          backgroundColor: context.scaffoldColor,
          appBar: AppBar(
            title: Text(S.t('sec_general'),
                style: const TextStyle(
                    fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
          ),
          body: StyleAtmosphereBackdrop(
              child: IgnorePointer(
                  ignoring: _working,
                  child: SafeArea(
                    top: false,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (_working) const LinearProgressIndicator(),
                        SettingsCard(
                            children: settingsWithDividers(context, [
                          SettingsEntryRow(
                            icon: Icons.dashboard_outlined,
                            title: S.tr('布局管理'),
                            onTap: () => Navigator.of(context)
                                .push(MaterialPageRoute<void>(
                              builder: (_) => const LayoutManagementPage(),
                            )),
                          ),
                          SettingsEntryRow(
                            icon: Icons.language_rounded,
                            title: S.t('set_language'),
                            value: AppLocale.current.label,
                            onTap: _selectLanguage,
                          ),
                        ])),
                        SettingsSectionLabel(S.tr('文字')),
                        SettingsCard(children: [
                          SettingsEntryRow(
                            icon: Icons.font_download_outlined,
                            title: S.t('set_font'),
                            value: _fontLabel,
                            onTap: _selectFont,
                          ),
                          Divider(height: 1, color: context.borderColor),
                          _fontSizeRow(),
                        ]),
                        SettingsSectionLabel(S.tr('触感与动效')),
                        SettingsCard(
                          children: settingsWithDividers(context, [
                            _hapticRow(),
                            _motionRow(),
                          ]),
                        ),
                        SettingsSectionLabel(S.tr('本机数据')),
                        SettingsCard(
                          children: settingsWithDividers(context, [
                            SettingsEntryRow(
                              icon: Icons.cleaning_services_outlined,
                              title: S.t('item_clear_cache'),
                              value: _cacheBytes == null
                                  ? null
                                  : AppCache.format(_cacheBytes!),
                              onTap: _working ? null : _confirmClearCache,
                            ),
                            if (widget.onClearData != null)
                              SettingsEntryRow(
                                icon: Icons.delete_forever_outlined,
                                title: S.t('item_clear_all'),
                                onTap: _working ? null : _confirmClearData,
                              ),
                          ]),
                        ),
                      ],
                    ),
                  ))),
        ));
  }

  List<String> get _levels => [
        S.t('off'),
        for (final label in UiPrefs.hapticChoices.skip(1)) S.tr(label),
      ];

  Widget _hapticRow() {
    final support = _support;
    if (support == null || support == HapticCapability.unavailable) {
      return SettingsInlineRow(
        icon: Icons.vibration_rounded,
        title: S.t('set_haptic'),
        trailing: support == null
            ? const SizedBox.square(
                dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Tooltip(
                message: S.tr('此设备不支持振动'),
                child: Icon(Icons.block_rounded, color: context.textTertiary)),
      );
    }
    final graded = support == HapticCapability.graded;
    return _LevelSelector(
      id: 'haptic',
      icon: Icons.vibration_rounded,
      title: S.t('set_haptic'),
      labels: graded ? _levels : [S.tr('关'), S.tr('开')],
      selected: graded ? UiPrefs.hapticLevel : (UiPrefs.haptics ? 1 : 0),
      onSelect: (index) async {
        setState(() {
          if (graded) {
            UiPrefs.setHapticLevel(index);
          } else {
            UiPrefs.setHaptics(index == 1);
          }
        });
        final level = UiPrefs.hapticLevel;
        Haptics.fire(level);
        await StorageService.saveUiHapticLevel(level);
        // 个别设备会报告可调振幅，却在第一次定幅请求时才返回异常。
        if (graded && level > 0 && mounted) {
          final support = await Haptics.capability();
          if (mounted && support != _support) {
            setState(() => _support = support);
          }
        }
      },
    );
  }

  Widget _motionRow() => _LevelSelector(
        id: 'motion',
        icon: Icons.animation_rounded,
        title: S.t('display_motion'),
        labels: _levels,
        selected: UiPrefs.motionLevel,
        onSelect: (index) async {
          setState(() {
            UiPrefs.setMotion(index / UiPrefs.motionSteps);
            _previewAtEnd = !_previewAtEnd;
          });
          await StorageService.saveUiMotion(UiPrefs.motion);
        },
        preview: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: context.surfaceColor,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: AnimatedAlign(
                  alignment: _previewAtEnd
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : UiPrefs.dur(const Duration(milliseconds: 650)),
                  curve: AppTheme.curveStandard,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: context.settingsAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(() => _previewAtEnd = !_previewAtEnd),
                child: Text(S.tr('播放')),
              ),
            ],
          ),
        ),
      );

  void _status(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmClearCache() async {
    if (_working) return;
    final size = _cacheBytes;
    final confirmed = await confirmSetting(
      context,
      S.t('item_clear_cache'),
      [
        if (size != null && size > 0)
          S.trArgs('可清理约 {size}', {'size': AppCache.format(size)}),
        S.tr('清理临时预览和图片缓存。已下载的资料、账号和课表会保留。'),
      ].join('\n\n'),
      S.t('clear'),
    );
    if (!confirmed || !mounted || _working) return;
    setState(() => _working = true);
    try {
      final freed = await AppCache.clear();
      if (!mounted) return;
      await _refreshStatus();
      _status(freed > 0
          ? S.trArgs('已释放 {size}', {'size': AppCache.format(freed)})
          : S.tr('没有释放磁盘空间'));
    } catch (_) {
      _status(S.tr('操作失败，请重试'));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _confirmClearData() async {
    if (_working) return;
    final confirmed = await confirmSetting(
      context,
      S.t('item_clear_all'),
      S.tr('将退出登录，并删除本机的账号、课表、待办、已下载资料及设置。\n\n'
          '此操作无法撤销，确定继续吗？'),
      S.t('clear'),
      destructive: true,
    );
    if (!confirmed || !mounted || _working || widget.onClearData == null) {
      return;
    }
    setState(() => _working = true);
    try {
      await widget.onClearData!();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      _status(S.tr('操作失败，请重试'));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }
}

/// 每一档均可直接点选。窄屏大字和较长的英文标签可另起一行。
class _LevelSelector extends StatelessWidget {
  const _LevelSelector({
    required this.id,
    required this.icon,
    required this.title,
    required this.labels,
    required this.selected,
    required this.onSelect,
    this.preview,
  });

  final String id;
  final IconData icon;
  final String title;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final Widget? preview;

  @override
  Widget build(BuildContext context) {
    final accent = context.settingsAccent;
    final radius = BorderRadius.circular(AppTheme.radiusMd);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 20, color: accent),
          const SizedBox(width: 12),
          Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textPrimary))),
        ]),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (ctx, constraints) {
          const gap = 4.0;
          final em = MediaQuery.textScalerOf(ctx).scale(AppTheme.fontSmall);
          final minWidth =
              em * (AppLocale.current == AppLanguage.en ? 5 : 2) + 8;
          final columns = ((constraints.maxWidth + gap) / (minWidth + gap))
              .floor()
              .clamp(1, labels.length);
          final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (var i = 0; i < labels.length; i++)
              SizedBox(
                  width: width,
                  child: Semantics(
                    selected: selected == i,
                    inMutuallyExclusiveGroup: true,
                    child: Material(
                      color: selected == i ? accent : context.subtleFill,
                      borderRadius: radius,
                      child: InkWell(
                        key: ValueKey('$id-$i'),
                        borderRadius: radius,
                        onTap: () => onSelect(i),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 7, horizontal: 2),
                            child: Center(
                                child: Text(labels[i],
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: AppTheme.fontSmall,
                                      fontWeight: selected == i
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: selected == i
                                          ? AppTheme.foregroundOn(accent)
                                          : context.textPrimary,
                                    ))),
                          ),
                        ),
                      ),
                    ),
                  )),
          ]);
        }),
        if (preview != null) ...[const SizedBox(height: 10), preview!],
      ]),
    );
  }
}
