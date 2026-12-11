import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/haptics.dart';
import '../services/storage_service.dart';
import '../services/ui_prefs.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_rows.dart';

/// 通用设置（子页，v1.0.9 新增；2026-12-08 收窄为「触感与动效」）。
///
/// 字体 / 字号 / 语言已并入「外观与个性化」：它们改的都是看得见的外观，
/// 和主题色、圆角放在一起才找得到。本页只留两类「体感」偏好：
///
///  · 振动强度（单按钮循环档，每切一档立刻试震）
///  · 动效强度（连续滑杆 + 可播放的小预览）
class GeneralSettingsPage extends StatefulWidget {
  const GeneralSettingsPage({super.key});

  @override
  State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
  /// 动效预览当前停在哪一端（点「播放」来回切换）。
  bool _previewAtEnd = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        title: Text(S.t('set_general'),
            style: const TextStyle(
                fontSize: AppTheme.fontTitle, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            MediaQuery.of(context).padding.bottom + 24,
          ),
          children: [
            SettingsSectionLabel(S.tr('触感与动效')),
            SettingsCard(
              children: settingsWithDividers(context, [
                SettingsInlineRow(
                  icon: Icons.vibration_rounded,
                  title: S.t('set_haptic'),
                  trailing: SettingsCycleChip(
                    label: UiPrefs.hapticLabel,
                    active: UiPrefs.hapticLevel > 0,
                    onTap: _cycleHaptic,
                  ),
                ),
                _motionRow(context),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _motionRow(BuildContext context) {
    final percent = (UiPrefs.motion * 100).round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.animation_rounded,
                  size: 20, color: AppTheme.primaryColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  S.t('display_motion'),
                  style: TextStyle(
                      fontSize: AppTheme.fontBody,
                      color: context.textPrimary),
                ),
              ),
              Text(
                percent == 0 ? S.t('off') : '$percent%',
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: context.textTertiary),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              activeTrackColor: AppTheme.primaryColor,
              inactiveTrackColor: context.borderColor,
              thumbColor: AppTheme.primaryColor,
              overlayColor: AppTheme.primaryColor.withValues(alpha: 0.12),
              thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 7, elevation: 0),
              overlayShape:
                  const RoundSliderOverlayShape(overlayRadius: 13),
            ),
            child: Slider(
              value: UiPrefs.motion,
              min: UiPrefs.minMotion,
              max: UiPrefs.maxMotion,
              label: '$percent%',
              onChanged: (v) => setState(() => UiPrefs.setMotion(v)),
              onChangeEnd: (v) async {
                await StorageService.saveUiMotion(v);
              },
            ),
          ),
          Row(
            children: [
              Text(S.t('off'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
              const Spacer(),
              Text(S.t('full'),
                  style: TextStyle(
                      fontSize: AppTheme.fontCaption,
                      color: context.textTertiary)),
            ],
          ),
          const SizedBox(height: 10),
          // 预览：一个圆点在这条轨道上左右移动，时长跟随当前动效强度。
          // 强度为 0 时几乎瞬间到位，用户能立刻看出差别。
          Container(
            height: 36,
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
                        color: AppTheme.primaryColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () =>
                      setState(() => _previewAtEnd = !_previewAtEnd),
                  child: Text(S.tr('播放')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 点一下切下一档，并立刻用新档位震一次（试震）。
  ///
  /// 为什么切到「关闭」时不震：那一档的语义就是「不要震」，
  /// 再震一下等于自己打自己脸。
  Future<void> _cycleHaptic() async {
    final level = UiPrefs.cycleHapticLevel();
    setState(() {});
    if (level > 0) Haptics.fire(level);
    await StorageService.saveUiHapticLevel(level);
  }
}
