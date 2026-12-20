import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/database/todo_database.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/models/message.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/services/auth_gate.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';
import 'package:xiyuan_pocket/services/handbook_repository.dart';
import 'package:xiyuan_pocket/services/inbox_prefs.dart';
import 'package:xiyuan_pocket/services/message_archive.dart';
import 'package:xiyuan_pocket/services/message_detail_cache.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/ui_prefs.dart';
import 'package:xiyuan_pocket/services/widget_sync_status.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('存储层原文引用缓存与守卫不变量', () {
    test('TodoDatabase 缓存命中返回独立拷贝，写入与重设 mock 立即生效', () async {
      SharedPreferences.setMockInitialValues({});
      final t1 = Todo(id: 't1', title: '复习高数', date: DateTime(2026, 12, 20));
      await TodoDatabase.instance.writeAll([t1]);

      final first = await TodoDatabase.instance.readAll();
      expect(first.map((e) => e.id), ['t1']);
      // 修改返回列表不得污染内部缓存
      first.clear();
      final second = await TodoDatabase.instance.readAll();
      expect(second.map((e) => e.id), ['t1']);

      // 重设 SharedPreferences 后缓存自动失效
      SharedPreferences.setMockInitialValues({});
      expect(await TodoDatabase.instance.readAll(), isEmpty);
    });

    test('MessageArchive 缓存命中且保留空列表守卫，clear 立即失效', () async {
      SharedPreferences.setMockInitialValues({});
      const msg = Message(
        id: 'm1',
        sourceId: 'jwc',
        title: '考试安排',
        date: '2026-12-20',
        url: 'https://example.com/1',
      );
      await MessageArchive.save('jwc', [msg]);
      final loaded = await MessageArchive.load('jwc');
      expect(loaded.length, 1);

      // 空列表守卫：绝不覆盖已有档案
      await MessageArchive.save('jwc', const []);
      expect((await MessageArchive.load('jwc')).length, 1);

      await MessageArchive.clear('jwc');
      expect(await MessageArchive.load('jwc'), isEmpty);
    });

    test('CourseStorage 多表缓存写透更新，换表与清盘不串数据', () async {
      SharedPreferences.setMockInitialValues({});
      final c = Course(
        id: 'c1',
        name: '编译原理',
        weekday: 1,
        startSlot: 1,
        endSlot: 2,
        colorValue: 0xFF185FA5,
      );
      await CourseStorage.saveCourses([c]);
      final r1 = await CourseStorage.loadCourses();
      final r2 = await CourseStorage.loadCourses();
      expect(r1.map((e) => e.name), ['编译原理']);
      expect(r2.map((e) => e.name), ['编译原理']);

      SharedPreferences.setMockInitialValues({});
      expect(await CourseStorage.loadCourses(), isEmpty);
    });
  });

  group('登录检查与主题/排版通知优化', () {
    test('AuthGate.isLoggedIn 与 StorageService.accountKey 不依赖 Keystore', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await AuthGate.isLoggedIn(), isFalse);

      SharedPreferences.setMockInitialValues({'user_username': '20260001'});
      expect(await AuthGate.isLoggedIn(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      final k1 = StorageService.accountKey(prefs);
      final k2 = StorageService.accountKey(prefs);
      expect(k1, isNotNull);
      expect(k1, k2);
    });

    test('UiPrefs.typographyNotifier 仅在字号/字体变化时触发，改振动/动效不触发', () {
      var typoTicks = 0;
      var allTicks = 0;
      void onTypo() => typoTicks++;
      void onAll() => allTicks++;
      UiPrefs.typographyNotifier.addListener(onTypo);
      UiPrefs.notifier.addListener(onAll);
      addTearDown(() {
        UiPrefs.typographyNotifier.removeListener(onTypo);
        UiPrefs.notifier.removeListener(onAll);
      });

      final origHaptic = UiPrefs.hapticLevel;
      final origMotion = UiPrefs.motion;
      final origFont = UiPrefs.fontFamily;

      UiPrefs.setHapticLevel((origHaptic + 1) % 5);
      UiPrefs.setMotion(origMotion > 0.5 ? 0.25 : 1.0);
      expect(typoTicks, 0);
      expect(allTicks, greaterThan(0));

      UiPrefs.setFontFamily(origFont == 'serif' ? 'sans-serif' : 'serif');
      expect(typoTicks, 1);

      // 还原
      UiPrefs.setHapticLevel(origHaptic);
      UiPrefs.setMotion(origMotion);
      UiPrefs.setFontFamily(origFont);
    });

    test('AppTheme.lightTheme 不受深色背景变更影响', () {
      final origDarkBg = AppTheme.backgroundDarkNotifier.value;
      addTearDown(() => AppTheme.setBackgroundDark(origDarkBg, refreshOverlay: false));

      final t1 = AppTheme.lightTheme;
      AppTheme.setBackgroundDark(const Color(0xFF101820), refreshOverlay: false);
      final t2 = AppTheme.lightTheme;
      expect(identical(t1, t2), isTrue);
    });
  });

  group('InboxPrefs 与 WidgetSyncStatus 优化回归', () {
    test('InboxPrefs 缓存命中并在 put/toggle 后正确失效', () async {
      SharedPreferences.setMockInitialValues({});
      final inbox = await InboxPrefs.load();
      const m = Message(
        id: '100',
        sourceId: 'jwc',
        title: '关于期末考试的通知',
        date: '2026-12-20',
        url: 'https://example.com/100',
      );
      await inbox.put('follow', ['  期末考试  ']);
      expect(inbox.matches(m, 'follow'), isTrue);
      await inbox.toggle('pin', m);
      expect(inbox.savedKeys('pin'), contains(m.key));
      expect(inbox.saved('pin').length, 1);

      await inbox.toggle('pin', m);
      expect(inbox.savedKeys('pin'), isEmpty);
    });

    test('WidgetSyncStatus 单键 JSON 写入与旧键向后兼容读取', () async {
      SharedPreferences.setMockInitialValues({
        'widget_sync_at': '2026-12-19T10:00:00',
        'widget_sync_ok': true,
        'widget_sync_week': 15,
        'widget_sync_count': 3,
        'widget_sync_table': '旧课表',
      });
      final legacy = await WidgetSyncStatus.read();
      expect(legacy.ok, isTrue);
      expect(legacy.week, 15);
      expect(legacy.courseCount, 3);
      expect(legacy.tableName, '旧课表');

      await WidgetSyncStatus.recordSuccess(
        week: 16,
        courseCount: 4,
        tableName: '新课表',
      );
      final updated = await WidgetSyncStatus.read();
      expect(updated.ok, isTrue);
      expect(updated.week, 16);
      expect(updated.courseCount, 4);
      expect(updated.tableName, '新课表');
    });
  });

  group('Wave 2/3 文件正文缓存、手册索引与扩展存储缓存', () {
    test('MessageDetailCache 写入独立文件而非 SP，且透明迁移旧 SP 正文', () async {
      final tmp = await Directory.systemTemp.createTemp('xiyuan_msg_cache_');
      MessageDetailCache.debugCacheDir = tmp;
      addTearDown(() async {
        MessageDetailCache.debugReset();
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      SharedPreferences.setMockInitialValues({
        'message_detail_jwc:legacy1': jsonEncode({
          'id': 'legacy1',
          'source_id': 'jwc',
          'title': '旧缓存通知',
          'date': '2026-12-01',
          'author': '教务处',
          'url': 'https://example.com/legacy1',
          'content': '旧正文内容',
          'attachments': const [],
        }),
      });

      // 新正文落独立文件，不写进 SharedPreferences
      const fresh = MessageDetail(
        id: 'new1',
        sourceId: 'jwc',
        title: '新文件缓存通知',
        date: '2026-12-20',
        author: '教务处',
        url: 'https://example.com/new1',
        content: '独立文件正文',
      );
      await MessageDetailCache.save(fresh);
      expect(await MessageDetailCache.exists('jwc', 'new1'), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('message_detail_jwc:new1'), isFalse);
      final loadedFresh = await MessageDetailCache.load('jwc', 'new1');
      expect(loadedFresh?.content, '独立文件正文');

      // 老 SP 正文可读且自动迁移
      final loadedLegacy = await MessageDetailCache.load('jwc', 'legacy1');
      expect(loadedLegacy?.content, '旧正文内容');

      await MessageDetailCache.clearAll();
      expect(await MessageDetailCache.load('jwc', 'new1'), isNull);
    });

    test('HandbookData 预建索引检索段落与表格准确一致', () {
      final data = HandbookRepository.fromJson({
        'meta': {'title': '测试手册'},
        'blocks': [
          {'kind': 'p', 'style': 'Heading 2', 'text': '第一章 学业与考试'},
          {'kind': 'p', 'style': 'Heading 3', 'text': '一、学士学位授予'},
          {'kind': 'p', 'text': '平均学分绩点达到要求即可授予学士学位。'},
          {
            'kind': 'tbl',
            'rows': [
              ['项目', '标准'],
              ['英语四级', '425分'],
            ],
          },
        ],
      });
      final hits1 = data.search('四级');
      final hits2 = data.search('四级');
      expect(hits1, isNotEmpty);
      expect(hits1.length, hits2.length);
      expect(hits1.first.isTable, isTrue);
      expect(hits1.first.text, contains('425'));
    });

    test('ExamStorage / CourseStorage / StorageService 读缓存返回防御拷贝且换号隔离',
        () async {
      SharedPreferences.setMockInitialValues({'user_username': '20260001'});
      await ExamStorage.addManualExam({
        'name': '数据结构期末',
        'date': '2026-12-28',
        'start_time': '09:00',
        'end_time': '11:00',
      });
      final e1 = await ExamStorage.loadExams();
      expect(e1.length, 1);
      e1.first['name'] = '被篡改';
      final e2 = await ExamStorage.loadExams();
      expect(e2.first['name'], '数据结构期末');

      await CourseStorage.saveTimeBlocks([
        {'start': 1, 'end': 1, 'time': '08:00\n08:45'},
      ]);
      final b1 = await CourseStorage.loadTimeBlocks();
      b1!.first['time'] = '00:00\n00:00';
      final b2 = await CourseStorage.loadTimeBlocks();
      expect(b2!.first['time'], '08:00\n08:45');

      final d1 = await CourseStorage.loadDisplaySettings();
      await CourseStorage.saveDisplaySettings({...d1, 'weekCount': 19});
      final d2 = await CourseStorage.loadDisplaySettings();
      d2['weekCount'] = 99;
      final d3 = await CourseStorage.loadDisplaySettings();
      expect(d3['weekCount'], 19);

      await StorageService.saveGradeCache({'semesters': [], 'gpa': 3.8});
      final g1 = await StorageService.loadGradeCache();
      expect(g1?['gpa'], 3.8);
      g1!['gpa'] = 0.0;
      final g2 = await StorageService.loadGradeCache();
      expect(g2?['gpa'], 3.8);
    });
  });
}
