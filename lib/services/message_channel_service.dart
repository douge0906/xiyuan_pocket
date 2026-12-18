import 'package:shared_preferences/shared_preferences.dart';

import 'campus/campus_info_crawler.dart';
import 'message_source.dart';
import 'sources/control_announcement_source.dart';
import 'sources/jwc_source.dart';

/// 消息栏目目录 + 订阅集合。
///
/// 【所有栏目一律平等】本文件里没有「内置特权」这一说：教务处只是一个
/// [MessageChannel.defaultSubscribed] 为 `true` 的普通栏目，用户一样能取消
/// 订阅。目录里每一项都能被关掉、也都能被重新打开。
///
/// 两条本地状态：
///  ① **栏目目录**：可订阅的全部栏目 —— **内置常量，不联网**
///     （抓取器随客户端发布，栏目清单属于静态配置，没有一处为「拿清单」发请求）。
///  ② **订阅集合**：用户勾选了哪些栏目。纯本地，不上传。
///
/// ⚠️ 存储键沿用旧版 `notice_channel_subscribed_v1` —— **故意不改**。
/// 改了名就等同于「老用户订阅被清空」，表现是升级后消息页突然只剩一个页签。
class MessageChannelService {
  MessageChannelService._();

  /// 沿用旧键（见类注释，改键 = 老用户订阅丢失）。
  static const String _kSubscribed = 'notice_channel_subscribed_v1';

  /// 控制台公告列的一次性迁移标记：老用户升级后自动多出「公告」列；
  /// 用户之后主动取消订阅，不会再被自动加回来。
  static const String _kControlNoticeAdded = 'control_notice_added_v1';

  /// 校园资讯栏目的说明文案。
  ///
  /// **键集合即「对外开放的栏目集合」** —— 名单以这里为准，
  /// 名称与可用性从 [CampusInfoCrawler] 取（单一真相，避免两处各写一遍而漂）。
  ///
  /// 刻意**不含** `notice`：那是主站的「通知公告」，内容与教务处公告重复，
  /// 摆在同一个页面上只会让用户看到两份几乎一样的列表。
  ///
  /// 🔴 加一栏要同时动两处：这里的说明文案 + [CampusInfoCrawler.columns] 的抓取
  /// 定义（id 必须一致）。只加一边 = `_toChannel` 的 assert 会在开发期炸，
  /// 发布版静默跳过 —— 表现为「勾了栏却没有页签」。
  static const Map<String, String> _campusDescs = {
    'news': '学校重要活动与对外交流',
    'express': '各学院的日常动态',
    'xgc': '奖助学金、评优与日常事务',
    'tw': '团学活动、志愿服务与公示',
    // ---- 2026-11-23 新增（2026-11-23 调研后加的，见 LOG.md）----
    // 挑这三栏的判据：① 现有六栏一条都不覆盖 ② 内容对学生是「可动作项」
    // （能报名 / 能查 / 要办卡），不是纯宣传稿 ③ 页面模板可确认解析（实测过）
    // ④ 更新频率 ≥ 每月一次（低于这个数就成了摆设）。
    'xkjs': '竞赛报名、赛事通知与获奖公示',
    'library': '开馆时间、借阅规则与数据库使用',
    'nic': '校园网故障、一卡通与信息化服务',
    // ---- 2026-11-24 新增（用户：「如果可以，再新增几个可订阅栏目」）----
    // 这两栏与上面三栏不重复，判据同上；实测过页面结构：
    //   · xsdt（讲座与学术）：日期结构与 main 模板逐字段一致，零改动复用
    //   · zzgl（奖学金与资助）：与学工处首页 10 条里只重复 2 条，
    //     且每条都带截止时间与金额，漏看一条可能直接损失一笔钱
    // 明确**不加**的：保卫处（5 条里 1 条是「机动车超速通报」，噪音大于价值）、
    // 后勤管理处（全是部门调研与培训会，学生无关）、主站通知公告（已评估，同 notices）。
    'xsdt': '讲座、学术报告与科技沙龙',
    'zzgl': '奖学金、助学金与困难认定',
  };

  /// 校园资讯栏目（顺序即展示顺序）。
  static List<MessageChannel> get campusChannels =>
      _campusDescs.entries.map(_toChannel).whereType<MessageChannel>().toList();

  /// 把「说明文案」条目补全成完整栏目（名称与可用性取自抓取器）。
  ///
  /// 目录里写了、抓取器里却没有这个栏目 = 两处配置漂了。开发期用 assert
  /// 直接暴露；发布版静默跳过，绝不让一个幽灵栏目把页面搞崩。
  static MessageChannel? _toChannel(MapEntry<String, String> e) {
    final col = CampusInfoCrawler.columnById(e.key);
    assert(col != null, '栏目「${e.key}」未在 CampusInfoCrawler 登记');
    if (col == null) return null;
    return MessageChannel(
      id: col.id,
      name: col.name,
      desc: e.value,
      badge: col.name,
      defaultSubscribed: const {'xgc', 'library', 'nic'}.contains(col.id),
    );
  }

  /// 仅在用户未指定顺序时前置公告，已取消订阅的栏目不会被自动加回。
  static List<String> orderedIds(Iterable<String> ids, List<String> custom) {
    final available = ids.toSet();
    final saved = custom.where(available.contains).toList();
    return <String>{
      if (available.contains(kDailyChannelId)) kDailyChannelId,
      ...saved,
      if (available.contains(kControlAnnouncementChannelId))
        kControlAnnouncementChannelId,
      for (final channel in allChannels)
        if (available.contains(channel.id)) channel.id,
      ...available,
    }.toList();
  }

  /// 全部可订阅栏目：教务处 + 控制台公告 + 校园资讯栏目。
  static List<MessageChannel> get allChannels => [
        kJwcChannel,
        kControlAnnouncementChannel,
        ...campusChannels,
      ];

  /// 默认订阅集合 = 所有 [MessageChannel.defaultSubscribed] 的栏目。
  ///
  static Set<String> get defaultSubscribedIds => {
        for (final c in allChannels)
          if (c.defaultSubscribed) c.id,
      };

  /// 读取订阅集合。
  ///
  /// **从未保存过** → 返回默认集合（教务处）；保存过 `[]`（用户把所有栏目都
  /// 关掉了）→ 返回空集。两者必须分开：不分开就会出现「用户关光了栏目，
  /// 下次启动又自己长回来」。
  static Future<Set<String>> loadSubscribed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_kSubscribed);
      if (raw == null) return defaultSubscribedIds;
      // 过滤掉已下线/不再开放的栏目 id（老版本存下的残留不会变成幽灵页签）。
      final known = {for (final c in allChannels) c.id};
      final result = raw.where(known.contains).toSet();
      // 一次性迁移：控制台公告列上线后，让已有订阅的老用户也看到它。
      // 用户保存过空集合（明确全关）时不强行加回。
      if (raw.isNotEmpty && !(prefs.getBool(_kControlNoticeAdded) ?? false)) {
        result.add(kControlAnnouncementChannelId);
        await prefs.setBool(_kControlNoticeAdded, true);
        await prefs.setStringList(_kSubscribed, result.toList(growable: false));
      }
      return result;
    } catch (_) {
      return defaultSubscribedIds;
    }
  }

  /// 保存订阅集合。
  static Future<void> saveSubscribed(Set<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kSubscribed, ids.toList(growable: false));
    } catch (_) {
      // 存储失败不影响本次使用（本次会话内订阅仍然生效）
    }
  }
}
