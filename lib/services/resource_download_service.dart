import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'cancel_token.dart';
import 'control_service.dart';
import 'resource_store.dart';

class DownloadedResource {
  const DownloadedResource({
    required this.fileId,
    required this.uploadId,
    required this.courseName,
    required this.name,
    required this.path,
    required this.kind,
    required this.size,
    required this.savedAt,
  });

  final int fileId;
  final int uploadId;
  final String courseName;
  final String name;
  final String path;
  final ResourceKind kind;
  final int size;
  final String savedAt;

  ResourceEntry get entry => ResourceEntry(
        name: name,
        kind: kind,
        fileId: fileId,
        uploadId: uploadId,
        size: size,
      );

  Map<String, dynamic> toJson() => {
        'fileId': fileId,
        'uploadId': uploadId,
        'courseName': courseName,
        'name': name,
        'path': path,
        'kind': kind.code,
        'size': size,
        'savedAt': savedAt,
      };

  static DownloadedResource? fromJson(Map<String, dynamic> json) {
    final path = (json['path'] ?? '').toString();
    final name = (json['name'] ?? '').toString();
    final kind = ResourceKind.tryFromCode((json['kind'] ?? '').toString());
    if (path.isEmpty || name.isEmpty || kind == null) return null;
    return DownloadedResource(
      fileId: int.tryParse((json['fileId'] ?? '').toString()) ?? 0,
      uploadId: int.tryParse((json['uploadId'] ?? '').toString()) ?? 0,
      courseName: (json['courseName'] ?? '').toString(),
      name: name,
      path: path,
      kind: kind,
      size: int.tryParse((json['size'] ?? '').toString()) ?? 0,
      savedAt: (json['savedAt'] ?? '').toString(),
    );
  }
}

/// 资源下载与缓存：预览走 cache，用户下载走文档目录。
/// 阅读器优先复用已下载到文档目录的文件，离线也能打开。
class ResourceDownloadService {
  ResourceDownloadService._();

  static String safeName(String name) {
    final value = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return value.isEmpty || value == '.' || value == '..' ? '_' : value;
  }

  static Future<String> cachePath(ResourceEntry entry) async {
    final root = await getApplicationCacheDirectory();
    return '${root.path}/resources/${entry.fileId}/${safeName(entry.name)}';
  }

  static Future<String> savedPath(
      ResourceEntry entry, String courseName) async {
    final root = await getApplicationDocumentsDirectory();
    return '${root.path}/resource_center/${safeName(courseName)}/${entry.fileId}/'
        '${safeName(entry.name)}';
  }

  static Future<String> documentPath(
      ResourceEntry entry, String courseName) async {
    final path = await savedPath(entry, courseName);
    final dir = File(path).parent;
    if (!await dir.exists()) await dir.create(recursive: true);
    return path;
  }

  /// 阅读前找本地文件：文档目录优先，其次预览缓存。
  static Future<String?> findLocal(
      ResourceEntry entry, String courseName) async {
    if (entry.fileId <= 0) return null;
    final document = await _existingDownload(entry, courseName);
    if (document != null) return document;

    final cache = File(await cachePath(entry));
    return await cache.exists() && await cache.length() > 0 ? cache.path : null;
  }

  static Future<String?> _existingDownload(
      ResourceEntry entry, String courseName) async {
    final file = File(await savedPath(entry, courseName));
    if (await file.exists() && await file.length() > 0) return file.path;
    // 旧版以文件名为路径，通过清单确认实际文件编号。
    final legacy = (await listDownloads()).where(
        (item) => item.fileId == entry.fileId && item.courseName == courseName);
    return legacy.firstOrNull?.path;
  }

  /// 确保预览文件存在。返回本地路径，失败抛 ControlFailure。
  static Future<String> ensureCached(
    ResourceEntry entry,
    String courseName, {
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    if (entry.fileId <= 0) {
      throw Exception('这份资源缺少文件编号');
    }
    final local = await findLocal(entry, courseName);
    if (local != null) return local;

    final path = await cachePath(entry);
    await _download(entry, path,
        preview: true, cancelToken: cancelToken, onProgress: onProgress);
    return path;
  }

  /// 本机已下载资源的清单（用于“我的下载”）。
  static Future<String> _manifestPath() async {
    final root = await getApplicationDocumentsDirectory();
    return '${root.path}/resource_center/.downloads.json';
  }

  static Future<List<DownloadedResource>> listDownloads() async {
    final manifest = File(await _manifestPath());
    if (!await manifest.exists()) return const [];
    try {
      final decoded = jsonDecode(await manifest.readAsString());
      if (decoded is! List) return const [];
      final items = <DownloadedResource>[];
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final item =
            DownloadedResource.fromJson(Map<String, dynamic>.from(raw));
        if (item == null) continue;
        final file = File(item.path);
        if (await file.exists() && await file.length() > 0) {
          items.add(item);
        }
      }
      items.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return items;
    } catch (_) {
      return const [];
    }
  }

  static Future<void>? _manifestTail;

  static Future<void> _editManifest(Future<void> Function() change) async {
    final previous = _manifestTail ?? Future<void>.value();
    final result = previous.then((_) => change());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _manifestTail = tail;
    try {
      await result;
    } finally {
      if (identical(_manifestTail, tail)) _manifestTail = null;
    }
  }

  static Future<void> _writeManifest(
      File manifest, List<DownloadedResource> items) async {
    final draft = File('${manifest.path}.part');
    await draft.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()),
        flush: true);
    await draft.rename(manifest.path);
  }

  static Future<void> _recordDownload(
    ResourceEntry entry,
    String courseName,
    String path,
  ) =>
      _editManifest(() async {
        final manifest = File(await _manifestPath());
        await manifest.parent.create(recursive: true);
        final existing = await listDownloads();
        final cleaned = existing.where((e) => e.path != path).toList();
        cleaned.insert(
          0,
          DownloadedResource(
            fileId: entry.fileId,
            uploadId: entry.uploadId,
            courseName: courseName,
            name: entry.name,
            path: path,
            kind: entry.kind,
            size: await File(path).length(),
            savedAt: DateTime.now().toIso8601String(),
          ),
        );
        await _writeManifest(manifest, cleaned);
      });

  static Future<void> deleteDownload(DownloadedResource item) =>
      _editManifest(() async {
        final file = File(item.path);
        if (await file.exists()) await file.delete();
        final manifest = File(await _manifestPath());
        if (await manifest.exists()) {
          final remaining = (await listDownloads())
              .where((e) => e.path != item.path)
              .toList();
          await _writeManifest(manifest, remaining);
        }
      });

  /// 保存到 App 文档目录，返回保存路径。
  static Future<String> saveToDocuments(
    ResourceEntry entry,
    String courseName, {
    bool force = false,
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final existing = await _existingDownload(entry, courseName);
    final path = existing ?? await documentPath(entry, courseName);
    if (force || existing == null) {
      await _download(entry, path,
          preview: false, cancelToken: cancelToken, onProgress: onProgress);
    }
    await _recordDownload(entry, courseName, path);
    return path;
  }

  static Future<void> _download(
    ResourceEntry entry,
    String path, {
    required bool preview,
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final parent = await File(path).parent.create(recursive: true);
    final staging = await parent.createTemp('.download-');
    final temporary = File('${staging.path}/content.part');
    try {
      final error = await ControlService.downloadResourceFile(
        fileId: entry.fileId,
        targetPath: temporary.path,
        preview: preview,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      if (error != null) throw error;
      await temporary.rename(path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // 临时目录可能已被系统缓存清理移除。
      }
    }
  }
}
