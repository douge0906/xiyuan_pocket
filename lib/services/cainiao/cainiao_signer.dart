import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 淘宝 H5（mtop）签名工具，与上游 `MtH5Signer` 同一套规则：
///
///   sign = md5("$token&$t&$appKey&$data") 的小写 32 位 hex
///   token = `_m_h5_tk` cookie 值里 `_` 之前的部分
///   `t` = 当前毫秒时间戳
///   `data` = 原样 JSON 字符串（**URL 编码前**，与最终发出去的那份一致）
///
/// 单独抽出是因为签名是纯函数，单测可对固定向量校验，不必真发请求。
class CainiaoSigner {
  CainiaoSigner._();

  static const String appKey = '12574478';

  /// `_m_h5_tk=abc123_1690000000000` → `abc123`。
  static String tokenOf(String? h5tk) {
    final v = h5tk ?? '';
    final i = v.indexOf('_');
    return i < 0 ? v : v.substring(0, i);
  }

  static String sign({
    required String token,
    required int t,
    required String data,
  }) {
    return md5.convert(utf8.encode('$token&$t&$appKey&$data')).toString();
  }
}
