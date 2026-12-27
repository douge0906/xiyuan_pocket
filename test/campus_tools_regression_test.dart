// 全部使用模拟数据和本地客户端，不发短信、不提交留言。
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/grade_stats.dart';
import 'package:xiyuan_pocket/models/study_models.dart';
import 'package:xiyuan_pocket/pages/tools/cainiao_page.dart';
import 'package:xiyuan_pocket/pages/tools/grade_query_page.dart';
import 'package:xiyuan_pocket/services/brief_prefs.dart';
import 'package:xiyuan_pocket/services/campus/jwgl_client.dart'
    show CampusException;
import 'package:xiyuan_pocket/services/cainiao/cainiao_client.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_store.dart';
import 'package:xiyuan_pocket/services/campus/campus_session.dart';
import 'package:xiyuan_pocket/services/campus/study_client.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/study_store.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

import 'package:xiyuan_pocket/services/cainiao/cainiao_photo.dart';
import 'package:xiyuan_pocket/widgets/code128_view.dart';
import 'package:xiyuan_pocket/widgets/deer_art.dart';
import 'package:xiyuan_pocket/pages/tools/principal_mailbox_page.dart';

class MockSchool extends Fake implements CampusSessionBase {
  MockSchool(
      {this.fail = false, this.secondaryFail = false, this.empty = false});
  final bool fail, secondaryFail, empty;

  static const html = """
    <div class="treeview"><input id="csrftoken" value="demo">
    <div xfyqjd_id='AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' jdkcsx='' leaf='' sfmjd='' yxxf='8' yqzdxf='160' sftg='0'>示例培养方案</div>
    <div xfyqjd_id='BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB' jdkcsx='' leaf='1' sfmjd='1' yxxf='2' yqzdxf='1' sftg='1'>示例必修课</div>
    <div xfyqjd_id='qtkcxfyq' jdkcsx='' leaf='1' sfmjd='1' yxxf='' yqzdxf='' sftg=''>其他课程</div>
    <div xfyqjd_id='cxcyqkxfyq' jdkcsx='' leaf='1' sfmjd='1' yxxf='' yqzdxf='' sftg=''>创新创业情况</div></div>
  """;
  @override
  Future<CampusResponse> get(
    String url, {
    Map<String, String>? headers,
    bool followRedirects = true,
  }) async =>
      const CampusResponse(
        statusCode: 200,
        body: html,
        url: 'https://school.invalid/',
      );
  @override
  Future<CampusResponse> postForm(
    String url,
    Map<String, String> form, {
    Map<String, String>? headers,
    bool followRedirects = true,
  }) async {
    final id = form['xfyqjd_id']!;
    final isMain = id.startsWith('BB');
    if ((isMain && fail) || (secondaryFail && id == 'qtkcxfyq')) {
      throw TimeoutException('simulated');
    }
    final rows = isMain && !empty
        ? [
            {'KCMC': '示例课程', 'XF': 2, 'KCH': 'demo'},
          ]
        : [];
    return CampusResponse(
      statusCode: 200,
      body: jsonEncode(rows),
      url: 'https://school.invalid/',
    );
  }
}

http.Response responseFor(List<dynamic> stations) => http.Response(
      jsonEncode({
        'ret': ['SUCCESS'],
        'data': {
          'data': {'stationPackageAssembleList': stations},
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
const parcel = {'waybillNo': 'TEST-A', 'status': '3', 'pickupCode': 'DEMO'};
const exampleStation = {
  'stationMessageDTO': {'stationName': '测试站点', 'stationId': 'demo'},
  'packageList': [parcel],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'user_username': 'demoA'});
    FlutterSecureStorage.setMockInitialValues({});
    await CainiaoStore.clear();
  });
  test('学业详情超时时，两个空板块不能覆盖已有课程', () async {
    final good = await StudyClient.fetch(MockSchool());
    int courses(StudyArchive a) =>
        a.blocks.fold<int>(0, (n, b) => n + b.courses.length);
    expect(courses(good), 1);
    expect(await StudyStore.save(good), isTrue);
    try {
      final bad = await StudyClient.fetch(MockSchool(fail: true));
      await StudyStore.save(bad);
    } on CampusException {
      // 通知页面读取失败并保留旧档案，也是可接受的处理方式。
    }
    final actual = (await StudyStore.load())!;
    expect(courses(actual), 1, reason: '缓存应保留原先的示例课程');
  });
  test('存储层切换学校账号后，不应再读取前一账号的菜鸟会话或包裹', () async {
    await CainiaoStore.saveCookies({'demo': 'mock-a'});
    await CainiaoStore.savePackages([parcel]);
    await StorageService.clearCredentials();
    await StorageService.saveUserConfig(const UserConfig(username: 'demoB'));
    final has = await CainiaoStore.hasSession();
    final count = (await CainiaoStore.loadPackages())?.length ?? 0;
    expect([has, count], [false, 0]);
  });
  test('菜鸟退出后，旧响应更新 Cookie 时也不能重新写入本地会话', () async {
    final recent = Completer<http.Response>();
    final began = Completer<void>();
    final client = CainiaoClient(
      {'demo': 'mock-a'},
      httpClient: MockClient((_) async {
        began.complete();
        return recent.future;
      }),
    );
    await CainiaoStore.saveCookies(client.jar);
    final pending = client.fetchStations();
    await began.future;
    await CainiaoStore.clear();
    expect(await CainiaoStore.hasSession(), isFalse);
    recent.complete(
      http.Response(
        '{"ret":["SUCCESS"],"data":{"stationPackageAssembleList":[]}}',
        200,
        headers: {'set-cookie': 'demo=mock-b; Path=/'},
      ),
    );
    await pending;
    expect(await CainiaoStore.hasSession(), isFalse);
  });
  test('绩点计算包含明确挂科的学分，跳过未出分和未给绩点的通过课', () {
    for (final failed in [59, 0, '不及格', '不合格', '未通过', '不通过']) {
      final g = CourseStats.from([
        {'xf': 2, 'jd': 4, 'cj': 90},
        {'xf': 2, 'jd': 0, 'cj': failed},
        {'xf': 2, 'jd': 0, 'cj': '通过'},
        {'xf': 2, 'jd': 0, 'cj': ''},
      ]);
      expect(g.gpa, 2);
      expect(g.gpaCredits, 4);
    }
  });
  test('包裹接口明确返回空列表时，可以正常返回空结果', () async {
    final client = CainiaoClient({
      'demo': 'test',
    }, httpClient: MockClient((_) async => responseFor([])));
    expect(await client.fetchStations(), isEmpty);
  });
  test('包裹接口业务失败且缺少列表时，应给出错误', () async {
    final c = CainiaoClient(
      {'demo': 'test'},
      httpClient: MockClient(
        (_) async =>
            http.Response('{"ret":["SUCCESS"],"data":{"success":false}}', 200),
      ),
    );
    await expectLater(c.fetchStations(), throwsA(isA<CainiaoException>()));
  });
  test('同一份包裹数据，列表读取与按运单补全应得到相同的取件码', () async {
    final c = CainiaoClient(
      {'demo': 'test'},
      httpClient: MockClient((_) async {
        return responseFor([exampleStation]);
      }),
    );
    final s = await c.fetchStations(pages: 1);
    expect(s.single.parcels.single.pickupCode, 'DEMO');
    final code = await c.resolvePickupCode('TEST-A');
    expect(code, 'DEMO');
  });
  testWidgets('点击退出菜鸟后，普通刷新结果也不能把会话和缓存写回来', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock-a'});
    int calls = 0;
    final firstResponse = Completer<http.Response>();
    await http.runWithClient(
      () async {
        await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
        await t.pump();
        await t.pump(const Duration(milliseconds: 150));
        expect(calls, 1);
        await t.tap(find.byTooltip('退出登录'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(find.text('退出登录'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(await CainiaoStore.hasSession(), false);
        firstResponse.complete(responseFor([exampleStation]));
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        final has = await CainiaoStore.hasSession();
        final n = (await CainiaoStore.loadPackages())?.length ?? 0;
        await t.pumpWidget(const SizedBox());
        expect([has, n], [false, 0]);
      },
      () => MockClient((r) async {
        calls++;
        if (calls == 1) return firstResponse.future;
        return responseFor([]);
      }),
    );
  });
  testWidgets('有缓存时，手动刷新失败需要保留明确的网络提示', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock-a'});
    await CainiaoStore.savePackages([
      {...parcel, 'stationId': 'demo', 'stationName': '示例站点'},
    ]);
    await http.runWithClient(
      () async {
        await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
        await t.pumpAndSettle();
        final warning = find.textContaining('网络连接失败');
        expect(warning, findsOneWidget);
        await t.tap(find.byTooltip('刷新'));
        await t.pumpAndSettle();
        expect(warning, findsOneWidget);
      },
      () => MockClient((r) async {
        return http.Response('unavailable', 503);
      }),
    );
  });
  testWidgets('320 逻辑像素宽、字号 130% 时，菜鸟引导页应能完整显示', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 600);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(320, 600),
            textScaler: TextScaler.linear(1.3),
          ),
          child: CainiaoPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('用淘宝账号登录'), findsOneWidget);
  });
  test('消息提醒默认手动隐藏，仍尊重用户的自动隐藏设置', () async {
    final prefs = await BriefPrefs.load();
    expect(prefs['auto'], 0);
    await prefs.set('auto', 1);
    expect((await BriefPrefs.load())['auto'], 1);
  });
  testWidgets('仅含选修课的学期，不把已计入全部的选修课标为另有选修', (t) async {
    await StorageService.saveGradeCache({
      'semesters': [
        {
          'name': '2025-2026-1',
          'courses': [
            {'kcmc': '示例选修', 'xf': 2, 'jd': 4, 'cj': '90', 'kcxzmc': '选修'},
          ],
        },
      ],
    });
    await http.runWithClient(() async {
      await t.pumpWidget(
        const ProviderScope(child: MaterialApp(home: GradeQueryPage())),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(find.text('示例选修'), findsOneWidget);
      expect(find.textContaining('另有选修'), findsNothing);
    }, () => MockClient((_) async => http.Response('offline', 503)));
  });
  testWidgets('有缓存时，较早的自动刷新结果不能覆盖后发的手动刷新结果', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock-a'});
    await CainiaoStore.savePackages([
      {...parcel, 'stationId': 'demo', 'stationName': '示例站点'},
    ]);
    int calls = 0;
    final old = Completer<http.Response>();
    await http.runWithClient(
      () async {
        await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        final refresh = find.byTooltip('刷新');
        expect(refresh, findsOneWidget);
        await t.tap(refresh);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        // 若已合并成同一请求，后续结果应由该请求负责。否则以新的空列表为准。
        final concurrent = calls > 1;
        old.complete(responseFor([exampleStation]));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        if (concurrent) expect(await CainiaoStore.loadPackages(), isEmpty);
        await t.pumpWidget(const SizedBox());
      },
      () => MockClient((r) async {
        calls++;
        return calls == 1 ? old.future : responseFor([]);
      }),
    );
  });
  testWidgets('320 逻辑像素宽、字号 130% 时，待取卡片应容纳取件码和运单号', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await CainiaoStore.saveCookies({'demo': 'mock-a'});
    const station = {
      'stationMessageDTO': {'stationName': '示例站点', 'stationId': 'demo'},
      'packageList': [
        {...parcel, 'upCpCode': 'ZTO', 'collectionTime': 1700000000000},
      ],
    };
    await http.runWithClient(() async {
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: CainiaoPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('TEST-A'), findsOneWidget);
    }, () => MockClient((r) async => responseFor([station])));
  });
  test('一个板块出错时可展示已有明细，不能刷新完整缓存时间', () async {
    final good = await StudyClient.fetch(MockSchool());
    expect(await StudyStore.save(good), isTrue);
    final before = await StudyStore.loadUpdatedAt();
    final partial = await StudyClient.fetch(MockSchool(secondaryFail: true));
    expect(partial.hasCourseDetails, isTrue);
    expect(StudyArchive.fromJson(partial.toJson()).partial, isTrue);
    expect(await StudyStore.save(partial), isFalse);
    final empty = await StudyClient.fetch(MockSchool(empty: true));
    expect(empty.blocks, isNotEmpty);
    expect(empty.isUnconfigured, isFalse);
    expect(await StudyStore.save(empty), isFalse);
    expect(await StudyStore.loadUpdatedAt(), before);
    expect((await StudyStore.load())!.partial, isFalse);
  });

  test('旧版未标注所属账号的数据不继承，迟到的写入不能污染新会话', () async {
    FlutterSecureStorage.setMockInitialValues({
      'cainiao_cookies': '{"sample":"old"}',
      'cainiao_meta': '{"nick":"old"}',
      'cainiao_packages': jsonEncode([parcel]),
      'cainiao_removed': '["test"]',
    });
    expect(await CainiaoStore.hasSession(), isFalse);
    expect(await CainiaoStore.loadMeta(), isEmpty);
    expect(await CainiaoStore.loadRemoved(), isEmpty);
    expect(await CainiaoStore.loadPackages(), isNull);
    final old = CainiaoStore.epoch;
    expect(await CainiaoStore.signIn({'demo': 'second'}, {'nick': 'Beta'}, old),
        isTrue);
    expect(await CainiaoStore.savePackages([parcel], expected: old), isFalse);
    expect(await CainiaoStore.saveRemoved({'old'}, expected: old), isFalse);
    expect(await CainiaoStore.saveCookies({'demo': 'old'}, expected: old),
        isFalse);
    expect(await CainiaoStore.loadCookies(), {'demo': 'second'});
    expect(await CainiaoStore.loadMeta(), {'nick': 'Beta'});
    expect(await CainiaoStore.loadRemoved(), isEmpty);
    expect(await CainiaoStore.loadPackages(), isNull);
  });

  test('包裹照片只允许可信 HTTPS，禁止重定向和携带登录凭据', () async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      for (final path in [
        'http://img.alicdn.com/a',
        'https://img.alicdn.com.invalid/a',
        'https://user@img.alicdn.com/a',
        'https://img.alicdn.com:444/a'
      ]) {
        expect(await CainiaoPhoto.load(path), isNull);
      }
      expect(requests, isEmpty);
      expect(await CainiaoPhoto.load('//img.alicdn.com/redirect'), isNull);
      expect(
          await CainiaoPhoto.load('https://img.alicdn.com/image'), [1, 2, 3]);
      expect(requests, hasLength(2));
      for (final req in requests) {
        expect(req.followRedirects, isFalse);
        expect(req.headers.containsKey('cookie'), isFalse);
        expect(req.headers.containsKey('authorization'), isFalse);
      }
    },
        () => MockClient((r) async {
              requests.add(r);
              if (r.url.path == '/redirect') {
                return http.Response('', 302,
                    headers: {'location': 'https://other.invalid/'});
              }
              return http.Response.bytes([1, 2, 3], 200,
                  headers: {'content-type': 'image/png'});
            }));
  });

  testWidgets('驿站按站点分组，取件码、运单号、快递公司和站名都可以搜索', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock'});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      expect(find.text('测试站点'), findsOneWidget);
      expect(find.text('TEST-A'), findsOneWidget);
      expect(find.text('TEST-B'), findsOneWidget);
      final search = find.byType(TextField);
      for (final value in ['190 81', 'testa', '中通']) {
        await t.enterText(search, value);
        await settlePage(t);
        expect(find.text('TEST-A'), findsOneWidget);
        expect(find.text('TEST-B'), findsNothing);
      }
      await t.enterText(search, '站点');
      await settlePage(t);
      expect(find.text('TEST-B'), findsOneWidget);
      await t.enterText(search, '**');
      await settlePage(t);
      expect(find.text('没有匹配的包裹'), findsOneWidget);
      expect(t.widget<DeerArt>(find.byType(DeerArt)).variant,
          EmptyArtVariant.search);
      await t.tap(find.text('清除搜索'));
      await settlePage(t);
      expect(find.text('TEST-B'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async => responseFor([
              {
                ...exampleStation,
                'packageList': [
                  {...parcel, 'pickupCode': '1-9-081', 'upCpCode': 'ZTO'},
                  {...parcel, 'waybillNo': 'TEST-B', 'pickupCode': '8-1-**'},
                ]
              },
            ])));
  });

  testWidgets('单件撤销保留其他本机取件记录，可以再恢复全部', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock'});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      for (final count in [1, 2]) {
        await t.tap(find.byTooltip('标记已取件').first);
        await settlePage(t);
        expect(await CainiaoStore.loadRemoved(), hasLength(count));
      }
      expect(find.text('包裹都取完啦'), findsOneWidget);
      expect(t.widget<DeerArt>(find.byType(DeerArt)).variant,
          EmptyArtVariant.done);
      await t.tap(find.text('撤销'));
      await settlePage(t);
      expect(await CainiaoStore.loadRemoved(), {'TEST-A'});
      expect(find.text('TEST-B'), findsOneWidget);
      expect(find.text('TEST-A'), findsNothing);
      await t.tap(find.text('恢复已移除的 1 件'));
      await settlePage(t);
      expect(await CainiaoStore.loadRemoved(), isEmpty);
      expect(find.text('TEST-A'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async => responseFor([
              {
                ...exampleStation,
                'packageList': [
                  parcel,
                  {...parcel, 'waybillNo': 'TEST-B'}
                ]
              },
            ])));
  });

  testWidgets('切换账号后不能借旧提示撤销取件', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock'});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      await t.tap(find.byTooltip('标记已取件'));
      await settlePage(t);
      final undo =
          t.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed;
      await CainiaoStore.clear();
      await CainiaoStore.saveCookies({'demo': 'different'});
      await CainiaoStore.saveRemoved({'TEST-A'});
      undo();
      await settlePage(t);
      expect(await CainiaoStore.loadRemoved(), {'TEST-A'});
      expect(find.text('用淘宝账号登录'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => responseFor([exampleStation])));
  });

  testWidgets('无包裹使用驿站小鹿，刷新失败后切换断网小鹿', (t) async {
    var failed = false;
    await CainiaoStore.saveCookies({'demo': 'mock'});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      expect(t.widget<DeerArt>(find.byType(DeerArt)).variant,
          EmptyArtVariant.parcel);
      failed = true;
      await t.tap(find.byTooltip('刷新'));
      await settlePage(t);
      expect(t.widget<DeerArt>(find.byType(DeerArt)).variant,
          EmptyArtVariant.offline);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              if (failed) throw http.ClientException('offline');
              return responseFor([]);
            }));
  });

  testWidgets('放大入库照片复用缩略图字节，切换账号立即关闭照片', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock'});
    var photos = 0;
    const url = 'https://img.alicdn.com/demo-test.png';
    final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      final thumb =
          find.byWidgetPredicate((w) => w is Image && w.image is ResizeImage);
      expect(thumb, findsOneWidget);
      final provider = t.widget<Image>(thumb).image;
      final ctx = t.element(thumb);
      await t.runAsync(() => precacheImage(provider, ctx));
      await settlePage(t);
      await t.tap(thumb);
      await settlePage(t);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(photos, 1);
      await CainiaoStore.clear();
      await settlePage(t);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.text('用淘宝账号登录'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              if (r.url.toString() == url) {
                photos++;
                return http.Response.bytes(pixel, 200,
                    headers: {'content-type': 'image/png'});
              }
              return responseFor([
                {
                  ...exampleStation,
                  'packageList': [
                    {...parcel, 'inStorePicUrl': url}
                  ]
                }
              ]);
            }));
  });

  testWidgets('取件记录未能写入时，原包裹会重新出现', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock'});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      FlutterSecureStorage.setMockInitialValues({});
      await t.tap(find.byTooltip('标记已取件'));
      await settlePage(t);
      expect(find.text('本次修改未能保存到本机'), findsOneWidget);
      expect(find.text('TEST-A'), findsOneWidget);
      expect(await CainiaoStore.loadRemoved(), isEmpty);
      await t.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => responseFor([exampleStation])));
  });

  testWidgets('全屏身份码到期立即隐去，断网只尝试一次，手动重试后恢复', (t) async {
    await CainiaoStore.saveCookies({'demo': 'mock-a'});
    var requests = 0;
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      await t.tap(find.text('身份码'));
      await settlePage(t);
      expect(requests, 1);
      await t.tap(find.byType(Code128View));
      await settlePage(t);
      expect(t.widget<Code128View>(find.byType(Code128View)).height, 130);
      await t.pump(const Duration(seconds: 171));
      await t.pump();
      expect(find.byType(Code128View), findsNothing);
      expect(find.text('重试'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      expect(requests, 2);
      await t.tap(find.text('重试'));
      await settlePage(t);
      expect(requests, 3);
      expect(find.byType(Code128View), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              if (r.url.path.toLowerCase().contains('identity')) {
                requests++;
                if (requests == 2) return http.Response('unavailable', 503);
                return http.Response(
                    '{"ret":["SUCCESS"],"data":{"identityCode":"DEMO123"}}',
                    200);
              }
              return responseFor([]);
            }));
  });

  testWidgets('淘宝返回两个账号时不代选，明确选择第二个后才继续', (t) async {
    final selected = <String>[];
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CainiaoPage()));
      await settlePage(t);
      Future<void> tap(String text) async {
        await t.tap(find.text(text).last);
        await settlePage(t);
      }

      await tap('用淘宝账号登录');
      await tap('继续登录');
      await t.enterText(find.byType(TextField).first, '10000000000');
      await tap('获取验证码');
      await t.enterText(find.byType(TextField).last, '1234');
      await tap('登录');
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      await tap('登录');
      expect(find.text('请选择要登录的淘宝账号'), findsOneWidget);
      expect(selected, isEmpty);
      expect(await CainiaoStore.hasSession(), isFalse);
      await tap('Beta');
      await tap('登录');
      expect(selected, ['demo2']);
      expect(await CainiaoStore.hasSession(), isTrue);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              final path = r.url.path;
              if (path.endsWith('login.htm')) {
                return http.Response('{"csrfId":"aaaaaaa"}', 200);
              }
              if (path.endsWith('/sendSms.do')) {
                return http.Response('{"smsToken":"sample"}', 200);
              }
              if (path.endsWith('/login.do')) {
                return http.Response(
                    '{"loginResult":"success","accounts":[{"uniqId":"demo1","taobaoNick":"Alpha"},{"uniqId":"demo2","taobaoNick":"Beta"}],"returnUrl":"https://login.m.taobao.com/continue.htm"}',
                    200);
              }
              if (path.endsWith('/continue.htm')) {
                selected.add(r.url.queryParameters['uniqId']!);
                return http.Response('done', 200, headers: {
                  'set-cookie': 'cookie2=demo; Path=/, unb=demo; Path=/'
                });
              }
              return responseFor([]);
            }));
  });

  testWidgets('短信登录遇到异常跳转时给出网页选项，不自动重发或使用错误会话', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => t.binding.setSurfaceSize(null));
    var sent = 0;
    var submitted = 0;
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: const CainiaoPage()));
      await settlePage(t);
      Future<void> tap(String text) async {
        final target = find.text(text).last;
        await t.ensureVisible(target);
        await t.tap(target);
        await settlePage(t);
      }

      await tap('用淘宝账号登录');
      await tap('继续登录');
      expect(find.text('改用淘宝网页登录'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '10000000000');
      await tap('获取验证码');
      await t.enterText(find.byType(TextField).last, '1234');
      await tap('登录');
      expect(find.text('淘宝登录跳转异常，请改用网页登录'), findsOneWidget);
      expect(find.text('网络连接失败，请稍后重试'), findsNothing);
      await tap('改用淘宝网页登录');
      expect(sent, 1);
      expect(submitted, 1);
      expect(await CainiaoStore.hasSession(), isFalse);
      await t.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              if (r.url.path.endsWith('login.htm')) {
                return http.Response('{"csrfId":"aaaaaaa"}', 200);
              }
              if (r.url.path.endsWith('/sendSms.do')) {
                sent++;
                return http.Response('{"smsToken":"sample"}', 200);
              }
              submitted++;
              return http.Response(
                  '{"hasError":false,"redirectUrl":"//other.invalid/"}', 200);
            }));
  });

  testWidgets('没有内嵌浏览器时信箱提供浏览器入口', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await t.pumpWidget(const MaterialApp(home: PrincipalMailboxPage()));
      await settlePage(t);
      expect(find.text('在浏览器中打开'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> settlePage(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 450));
  await t.pump();
}
