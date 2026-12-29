import 'package:flutter/material.dart';

/// 同一次使用中，个人页的眼睛同时控制服务页余额卡下的宿舍。
/// 在主页面内共享一个开关，不存储任何身份信息。
class ProfileMaskScope extends InheritedNotifier<ValueNotifier<bool>> {
  const ProfileMaskScope({
    super.key,
    required ValueNotifier<bool> masked,
    required super.child,
  }) : super(notifier: masked);

  static ValueNotifier<bool>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileMaskScope>()?.notifier;
}
