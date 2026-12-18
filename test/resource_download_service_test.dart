import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:xiyuan_pocket/services/app_cache.dart';
import 'package:xiyuan_pocket/services/resource_download_service.dart';
import 'package:xiyuan_pocket/services/resource_store.dart';

class _LocalPaths extends PathProviderPlatform {
  _LocalPaths(this.documents, this.cache);
  final String documents;
  final String cache;

  @override
  Future<String?> getApplicationDocumentsPath() async => documents;

  @override
  Future<String?> getApplicationCachePath() async => cache;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory documents;
  late Directory cache;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('xiyuan-resource-test');
    documents = await Directory('${root.path}/docs').create();
    cache = await Directory('${root.path}/cache').create();
    final platform = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _LocalPaths(documents.path, cache.path);
    addTearDown(() async {
      PathProviderPlatform.instance = platform;
      await root.delete(recursive: true);
    });
  });

  const first =
      ResourceEntry(fileId: 20, name: '复习.pdf', kind: ResourceKind.examPaper);
  const second =
      ResourceEntry(fileId: 21, name: '复习.pdf', kind: ResourceKind.examPaper);
  const course = '高等数学';

  test('同名文件按资源编号独立保存，并发登记不丢条目', () async {
    final paths = await Future.wait([
      ResourceDownloadService.documentPath(first, course),
      ResourceDownloadService.documentPath(second, course),
    ]);
    expect(paths[0], isNot(paths[1]));
    await File(paths[0]).writeAsString('first');
    await File(paths[1]).writeAsString('second');
    expect(
        await Future.wait([
          ResourceDownloadService.saveToDocuments(first, course),
          ResourceDownloadService.saveToDocuments(second, course),
        ]),
        paths);
    final downloads = await ResourceDownloadService.listDownloads();
    expect(downloads.map((item) => item.fileId).toSet(), {20, 21});
  });

  test('沿用旧版下载路径并优先于预览缓存', () async {
    final legacy = File('${documents.path}/resource_center/$course/复习.pdf');
    await legacy.parent.create(recursive: true);
    await legacy.writeAsString('downloaded');
    final manifest = File('${documents.path}/resource_center/.downloads.json');
    await manifest.writeAsString(jsonEncode([
      {
        'fileId': 20,
        'uploadId': 1,
        'name': first.name,
        'courseName': course,
        'path': legacy.path,
        'kind': 'exam_paper',
      },
    ]));
    final preview = File(await ResourceDownloadService.cachePath(first));
    await preview.parent.create(recursive: true);
    await preview.writeAsString('preview');
    expect(await ResourceDownloadService.findLocal(first, course), legacy.path);
    expect(await ResourceDownloadService.saveToDocuments(first, course),
        legacy.path);
    expect(await ResourceDownloadService.listDownloads(), hasLength(1));
    expect(await ResourceDownloadService.findLocal(second, course), isNull);
  });

  test('清理缓存按删除内容计数，并保留下载', () async {
    final download = await File('${documents.path}/download.pdf')
        .writeAsBytes(List.filled(20, 1));
    final cacheFile = await File('${cache.path}/preview.pdf')
        .writeAsBytes(List.filled(10, 1));
    expect(await AppCache.clear(), 10);
    expect(await cacheFile.exists(), isFalse);
    expect(await download.exists(), isTrue);
    expect(await AppCache.clear(), 0);
  });
}
