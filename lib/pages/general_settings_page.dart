import '../widgets/feature_tip.dart';
import 'local_data_page.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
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

  static Future<void> selectLanguage(BuildContext context) async {
    final language = await chooseSetting<AppLanguage>(
      context,
      title: S.t('set_language'),
      current: AppLocale.current,
      options: [for (final lang in AppLanguage.values) (lang, lang.label)],
    );
    if (language == null || language == AppLocale.current || !context.mounted) {
      return;
    }
    await AppLocale.setLanguage(language);
  }

  static Future<void> selectFont(BuildContext context) async {
    final family = await chooseSetting<String>(
      context,
      title: S.t('set_font'),
      current: UiPrefs.fontFamily,
      options: [
        for (final (name, label) in UiPrefs.fontChoices) (name, S.tr(label))
      ],
    );
    if (family == null || family == UiPrefs.fontFamily || !context.mounted) {
      return;
    }
    UiPrefs.setFontFamily(family);
    await StorageService.saveUiFontFamily(family);
  }

  final Future<void> Function()? onClearData;

  @override
  State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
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
    await GeneralSettingsPage.selectLanguage(context);
    if (mounted) setState(() {});
  }

  String get _fontLabel {
    for (final f in UiPrefs.fontChoices) {
      if (f.$1 == UiPrefs.fontFamily) return S.tr(f.$2);
    }
    return S.tr('系统默认');
  }

  Future<void> _selectFont() async {
    await GeneralSettingsPage.selectFont(context);
    if (mounted) setState(() {});
  }

  /// 滑动时整页文字跟随调整，松手后保存。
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: !_working,
        child: StyledPageScaffold(
          appBar: AppBar(
            title: Text(S.t('sec_general'),
                style: const TextStyle(
                    fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
          ),
          body: IgnorePointer(
              ignoring: _working,
              child: SafeArea(
                top: false,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_working) const LinearProgressIndicator(),
                    SettingsSectionLabel(S.tr('基础设置')),
                    SettingsCard(
                      children: settingsWithDividers(context, [
                        SettingsEntryRow(
                          icon: Icons.font_download_outlined,
                          title: S.t('set_font'),
                          value: _fontLabel,
                          onTap: _selectFont,
                        ),
                        _fontSizeRow(),
                        SettingsEntryRow(
                          icon: Icons.language_rounded,
                          title: S.t('set_language'),
                          value: AppLocale.current.label,
                          onTap: _selectLanguage,
                        ),
                        SettingsEntryRow(
                          icon: Icons.dashboard_outlined,
                          title: S.tr('布局管理'),
                          onTap: () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(
                            builder: (_) => const LayoutManagementPage(),
                          )),
                        ),
                      ]),
                    ),
                    SettingsSectionLabel(S.tr('触感与动效')),
                    SettingsCard(
                      children: settingsWithDividers(context, [
                        _hapticRow(),
                        _motionRow(),
                        SettingsEntryRow(
                          icon: Icons.tips_and_updates_outlined,
                          title: '使用技巧',
                          onTap: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => const UsageTipsPage())),
                        ),
                      ]),
                    ),
                    SettingsSectionLabel(S.tr('本机数据')),
                    SettingsCard(
                      children: settingsWithDividers(context, [
                        SettingsEntryRow(
                          icon: Icons.folder_zip_outlined,
                          title: '本机数据与备份',
                          onTap: _working ? null : () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => const LocalDataPage())),
                        ),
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
              )),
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
    return _LevelButton(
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

  Widget _motionRow() => _LevelButton(
        id: 'motion',
        icon: Icons.animation_rounded,
        title: S.t('display_motion'),
        labels: _levels,
        selected: UiPrefs.motionLevel,
        onSelect: (index) async {
          setState(() => UiPrefs.setMotion(index / UiPrefs.motionSteps));
          await StorageService.saveUiMotion(UiPrefs.motion);
        },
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
        kIsWeb
            ? '清理浏览器里的临时缓存。已下载的资料、账号和课表会保留。'
            : S.tr('清理临时预览和图片缓存。已下载的资料、账号和课表会保留。'),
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

/// 右侧只保留当前档位。点按循环切换，点到最后一档后回到关闭。
class _LevelButton extends StatelessWidget {
  const _LevelButton({
    required this.id,
    required this.icon,
    required this.title,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final String id;
  final IconData icon;
  final String title;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final next = (selected + 1) % labels.length;
    final t = context.tokens;
    final radius =
        BorderRadius.circular(t.useHardShadow ? 0 : AppTheme.radiusMd);
    final ink = selected == 0 ? context.textSecondary : context.settingsAccent;
    final duration =
        MediaQuery.disableAnimationsOf(context) || UiPrefs.motionOff
            ? Duration.zero
            : UiPrefs.dur(const Duration(milliseconds: 240));
    return LayoutBuilder(builder: (context, constraints) {
      // 为长英文标签留足宽度，同时保证左侧标题不被挤出屏幕。
      final wide = AppLocale.current == AppLanguage.en;
      final width = (constraints.maxWidth * (wide ? .40 : .29))
          .clamp(68.0, wide ? 138.0 : 92.0);
      return SettingsInlineRow(
        icon: icon,
        title: title,
        trailing: Semantics(
          hint: S.trArgs('点按切换到{level}', {'level': labels[next]}),
          child: SizedBox(
            width: width,
            height: 48,
            child: TextButton(
              key: ValueKey('$id-level'),
              onPressed: () => onSelect(next),
              style: TextButton.styleFrom(
                foregroundColor: ink,
                backgroundColor: selected == 0
                    ? context.subtleFill
                    : Color.alphaBlend(
                        ink.withValues(alpha: .10), t.solidSurface),
                side: t.useHardShadow
                    ? BorderSide(
                        color: t.cardStrokeColor, width: t.smallBorderWidth)
                    : BorderSide.none,
                shape: RoundedRectangleBorder(borderRadius: radius),
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(labels[selected],
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: FontWeight.w600,
                          )),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: selected / labels.length,
                    duration: duration,
                    curve: AppTheme.curveStandard,
                    child: const Icon(Icons.sync_rounded, size: 16),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
