import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/balance_detail_pages.dart';
import 'package:xiyuan_pocket/pages/recharge_webview_page.dart';
import 'package:xiyuan_pocket/services/campus/webvpn.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/services/net_mode.dart';

void main() {
  const base = DormService.base;
  const warm = '$base/plat/?name=loginTransit';
  const target = DormService.cardBagUrl;
  const links = (warmup: warm, target: target);
  const pay = '$base/charge-app?name=pays&id=448';
  const home = '$base/plat/shouyeUser';
  const transit = '$base/plat/loginTransit';

  tearDown(() {
    NetMode.notifier.value = CampusNetMode.direct;
    DormService.debugEnsureNetworkFresh = null;
    DormService.debugSno = null;
    DormService.debugPwd = null;
    DormService.clearToken();
  });

  test('直连不绕网关，校外才包装，离线无地址', () {
    expect(DormService.cardBagRechargeUrl(), target);
    NetMode.notifier.value = CampusNetMode.webvpn;
    expect(DormService.cardBagRechargeUrl(), WebVpn.wrapUrl(target));
    NetMode.notifier.value = CampusNetMode.offline;
    expect(DormService.cardBagRechargeUrl(), isNull);
  });

  test('电费取票期间切网时丢弃旧地址，离线不发起登录', () async {
    var mode = CampusNetMode.direct;
    var calls = 0;
    Future<RechargeLinks?> start() => prepareRecharge(
          ensureNetwork: () async {},
          network: () => mode,
          prepare: () async {
            calls++;
            final url =
                mode == CampusNetMode.direct ? pay : WebVpn.wrapUrl(pay);
            mode = CampusNetMode.webvpn;
            return url;
          },
        );
    expect(await start(), (warmup: null, target: WebVpn.wrapUrl(pay)));
    mode = CampusNetMode.offline;
    expect(await start(), isNull);
    expect(calls, 2);
  });

  test('网络探测期间已返回，不再触发登录', () async {
    var active = true;
    final result = await prepareRecharge(
      active: () => active,
      ensureNetwork: () async {
        active = false;
      },
      prepare: () async => fail('界面已关闭'),
    );
    expect(result, isNull);
  });

  test('网关只允许相同内网站点的中转或门户跳转，其他内网站点无效', () {
    RechargeStep step(String url) =>
        rechargeStep(url, url, WebVpn.wrapUrl(warm), WebVpn.wrapUrl(target));
    expect(step(WebVpn.wrapUrl(home)), RechargeStep.openTarget);
    expect(step(WebVpn.wrapUrl('$base/campus-card/campusCard?appId=27')),
        RechargeStep.openTarget);
    expect(step(WebVpn.wrapUrl(transit)), RechargeStep.openTarget);
    expect(step(WebVpn.wrapUrl(target)), RechargeStep.ready);
    expect(step(WebVpn.wrapUrl('http://10.0.0.2/plat/shouyeUser')),
        RechargeStep.wait);
    expect(step('${WebVpn.gateway}/login?next=/campus-card/cardRecharge'),
        RechargeStep.login);
    expect(step(WebVpn.wrapUrl('$base/plat/login')), RechargeStep.login);
    expect(step(WebVpn.wrapUrl('$base/plat/?name=Login')), RechargeStep.login);
    expect(step('about:blank'), RechargeStep.wait);
  });

  test('电费入口要等 H5 进入缴费路由，登录参数不能冒充登录页或缴费页', () {
    RechargeStep step(String url) => rechargeStep(url, url, null, pay);
    expect(step(pay), RechargeStep.wait);
    expect(step('$base/charge-app/#/pays?id=448'), RechargeStep.ready);
    expect(step('$base/charge-app#/login?redirect=/pays'), RechargeStep.login);
    expect(
        step('$base/berserker-base/redirect?type=login'), RechargeStep.login);
    expect(step('$base/charge-app#/confirmPay'), RechargeStep.wait);
    expect(step('https://wxcas.cwxu.edu.cn/lyuapServer/login'),
        RechargeStep.login);
  });

  test('登录脚本比页面回调慢，经过门户后只打开一次真正的充值页', () async {
    var page = warm;
    var readyChecks = 0;
    var opens = 0;
    final result = await waitForRecharge(
      links: links,
      active: () => readyChecks < 6,
      currentUrl: () async => page,
      pageReady: () async {
        readyChecks++;
        if (readyChecks == 1) {
          page = transit;
          return false;
        }
        if (readyChecks == 2) page = home; // 读取状态时路由又变化
        return true;
      },
      loadTarget: (uri) async {
        expect(page, home);
        expect(readyChecks, 3);
        expect(uri.toString(), target);
        opens++;
        page = target;
      },
    );
    expect(opens, 1);
    expect(result, RechargeStep.ready);
  });

  test('学校自行跳到充值页后不再重复加载，离开后迟到的回调也不再跳转', () async {
    var active = true;
    Future<RechargeStep> start(String page) => waitForRecharge(
          links: links,
          active: () => active,
          currentUrl: () async => page,
          pageReady: () async {
            if (page == warm) active = false;
            return true;
          },
          loadTarget: (_) async => fail('不应重复导航'),
        );
    expect(await start(target), RechargeStep.ready);
    expect(await start(warm), RechargeStep.wait);
  });

  test('登录路由短暂出现时继续等待，停留时才要求重新认证', () async {
    var reads = 0;
    Future<RechargeStep> start(bool transient) => waitForRecharge(
          links: (warmup: null, target: pay),
          active: () => true,
          currentUrl: () async => transient && reads++ > 0
              ? '$base/charge-app#/pays?id=448'
              : '$base/charge-app#/login',
          pageReady: () async => true,
          loadTarget: (_) async => fail('不能重放电费请求'),
        );
    expect(await start(true), RechargeStep.ready);
    expect(await start(false), RechargeStep.login);
  });

  for (final card in [true, false]) {
    testWidgets('${card ? '一卡通' : '电费'}快速连点只进一次，准备中禁止刷新，返回后不再跳转',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      DormService.debugSno = '';
      DormService.debugPwd = '';
      final gate = Completer<void>();
      DormService.debugEnsureNetworkFresh = () => gate.future;
      await tester.pumpWidget(MaterialApp(
          home: card
              ? const CardBalancePage(balance: 50)
              : const ElectricityPage(
                  info: null,
                  dorm: DormInfo(
                      feeitemid: 449,
                      buildingValue: 'mock',
                      buildingName: '李九',
                      room: '101'),
                )));
      await tester.pump();
      // 同一帧连续调用，连按钮禁用的重建时间也不留。
      final tap = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '充值'))
          .onPressed!;
      tap();
      tap();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final route = find.byType(RechargeWebViewPage, skipOffstage: false);
      expect(route, findsOneWidget);
      expect(tester.widget<RechargeWebViewPage>(route).feeitemid,
          card ? null : 449);
      expect(
          tester
              .widget<IconButton>(
                  find.widgetWithIcon(IconButton, Icons.refresh_rounded))
              .onPressed,
          isNull);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      gate.complete();
      // 详情页的空状态插画会循环播放，只推进返回动画和异步回调。
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(route, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
