import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/invite_perk.dart';

void main() {
  group('邀请福利的解析', () {
    test('服务端给了列表就照用（顺序即展示顺序）', () {
      final perks = InvitePerk.listFrom([
        {'title': '甲', 'detail': '甲的说明'},
        {'title': '乙'},
      ]);
      expect(perks.map((e) => e.title).toList(), ['甲', '乙']);
      expect(perks.first.detail, '甲的说明');
      expect(perks.last.detail, '');
    });

    test('没有标题的条目直接丢掉，不显示空卡', () {
      final perks = InvitePerk.listFrom([
        {'title': '  '},
        {'detail': '只有正文'},
        {'title': '留下我'},
      ]);
      expect(perks.map((e) => e.title).toList(), ['留下我']);
    });

    test('字段缺失或类型不对时退回兜底三条', () {
      expect(InvitePerk.listFrom(null).length, InvitePerk.fallback.length);
      expect(InvitePerk.listFrom('不是数组').length, InvitePerk.fallback.length);
      // 显式空数组是合法配置：活动暂停时确实可以什么都不给。
      expect(InvitePerk.listFrom(const []), isEmpty);
    });

    test('兜底里必须带上这次的第三条福利（拉新人代做网课）', () {
      // 2026-11-30 用户加的规则，兜底里少一条就等于断网用户看不到。
      expect(
        InvitePerk.fallback.any((e) => e.title.contains('2 门网课')),
        isTrue,
      );
    });
  });
}
