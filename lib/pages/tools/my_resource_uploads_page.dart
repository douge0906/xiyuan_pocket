import 'package:flutter/material.dart';

import '../../services/app_locale.dart';
import '../../services/auth_gate.dart';
import '../../services/control_service.dart';
import '../../theme/app_theme.dart';

import '../../widgets/state_views.dart';

class MyResourceUploadsPage extends StatefulWidget {
  const MyResourceUploadsPage({super.key});

  @override
  State<MyResourceUploadsPage> createState() => _MyResourceUploadsPageState();
}

class _MyResourceUploadsPageState extends State<MyResourceUploadsPage>
    with WidgetsBindingObserver {
  bool _loading = true;
  String? _error;
  int _contributions = 0;
  int _downloads = 0;
  List<Map<String, dynamic>> _items = const [];
  Map<int, String> _statuses = {};
  bool _statusesReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 审核结果在控制台异步产生；回到前台时静默刷新，不打断当前浏览。
    if (state == AppLifecycleState.resumed) _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    // 先分清「没登录」和「连不上」：控制端在两种情况下都返回 null，
    // 混成一句话会让用户以为是网络问题，反复重试也解不开。
    if (!await AuthGate.isLoggedIn()) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = '请先登录后再查看';
      });
      return;
    }
    final data = await ControlService.fetchMyUploads();
    if (!mounted) return;
    if (data == null) {
      if (silent) return;
      setState(() {
        _loading = false;
        _error = S.tr('无法连接资源服务：可能无网络或尚未登录');
      });
      return;
    }
    final stats = data['stats'];
    final items = data['items'];
    final nextItems = items is List
        ? items
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    final nextStatuses = <int, String>{
      for (final item in nextItems)
        (item['id'] as num?)?.toInt() ?? 0:
            (item['status'] ?? '').toString(),
    };
    final changed = <Map<String, dynamic>>[];
    if (_statusesReady) {
      for (final item in nextItems) {
        final id = (item['id'] as num?)?.toInt() ?? 0;
        final old = _statuses[id];
        final now = (item['status'] ?? '').toString();
        if (old != null && old != now) changed.add(item);
      }
    }
    setState(() {
      _contributions =
          stats is Map ? (stats['contributions'] as num?)?.toInt() ?? 0 : 0;
      _downloads =
          stats is Map ? (stats['downloads'] as num?)?.toInt() ?? 0 : 0;
      _items = nextItems;
      _statuses = nextStatuses;
      _statusesReady = true;
      _loading = false;
      _error = null;
    });
    if (changed.isNotEmpty) {
      final messages = changed
          .map((item) => S.trArgs('{course}：{status}', {
                'course': item['courseName'] ?? S.tr('资源'),
                'status':
                    _statusLabel((item['status'] ?? '').toString()),
              }))
          .join('\n');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(S.trArgs('审核结果更新\n{messages}', {'messages': messages}))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return Scaffold(
      backgroundColor: isDark ? context.scaffoldColor : Colors.white,
      appBar: AppBar(
        title: Text(S.tr('我的上传'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: context.cardColor,
        elevation: 0,
      ),
      body: _loading
          ? const LoadingState()
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!,
                          style: TextStyle(
                              fontSize: AppTheme.fontSmall, color: context.textTertiary)),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _load,
                        child: Text(S.tr('重试')),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      Row(
                        children: [
                          _stat('贡献数', _contributions),
                          const SizedBox(width: 10),
                          _stat('下载量', _downloads),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 60),
                          child: Center(
                            child: Text(S.tr('还没有上传记录'),
                                style: TextStyle(
                                    fontSize: AppTheme.fontSmall,
                                    color: context.textTertiary)),
                          ),
                        )
                      else
                        for (final item in _items) ...[
                          _uploadCard(item),
                          const SizedBox(height: 10),
                        ],
                    ],
                  ),
                ),
    );
  }

  Widget _stat(String label, int value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: AppTheme.radiusMdAll,
          border: Border.all(color: context.borderColor),
        ),
        child: Column(
          children: [
            Text('$value',
                style: const TextStyle(
                    fontSize: 21, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(S.tr(label),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textTertiary)),
          ],
        ),
      ),
    );
  }

  Widget _uploadCard(Map<String, dynamic> item) {
    final status = (item['status'] ?? '').toString();
    final files = item['files'];
    final fileList = files is List
        ? files.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final area = _areaLabel((item['area'] ?? '').toString());
    final reviewNote = (item['reviewNote'] ?? '').toString().trim();
    final note = (item['note'] ?? '').toString().trim();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: AppTheme.radiusMdAll,
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (item['courseName'] ?? '').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: AppTheme.fontBody, fontWeight: FontWeight.w600),
                ),
              ),
              _statusPill(status),
            ],
          ),
          if ((item['bookName'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                (item['bookName'] ?? '').toString(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textSecondary),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            '$area · ${(item['createdAt'] ?? '').toString()}',
            style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textTertiary),
          ),
          if (fileList.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final f in fileList)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '${_kindLabel((f['area'] ?? '').toString())} · '
                  '${(f['name'] ?? '').toString()} · '
                  '${_fmtBytes((f['size'] as num?)?.toInt() ?? 0)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall, color: context.textSecondary),
                ),
              ),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(S.trArgs('备注：{note}', {'note': note}),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall, color: context.textSecondary)),
          ],
          if ((status == 'rejected' || status == 'removed') &&
              reviewNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
                S.trArgs('{reason}：{note}', {
                  'reason': status == 'removed'
                      ? S.tr('下架原因')
                      : S.tr('拒绝原因'),
                  'note': reviewNote,
                }),
                style: TextStyle(
                    fontSize: AppTheme.fontSmall,
                    color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }

  Widget _statusPill(String status) {
    final (text, color) = switch (status) {
      'approved' => (S.tr('已通过'), Colors.green),
      'rejected' => (S.tr('已拒绝'), Theme.of(context).colorScheme.error),
      'removed' => (S.tr('已下架'), Theme.of(context).colorScheme.error),
      _ => (S.tr('待审核'), Colors.orange),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text,
          style: TextStyle(fontSize: AppTheme.fontCaption, color: color)),
    );
  }

  String _statusLabel(String status) => switch (status) {
        'approved' => S.tr('已通过'),
        'rejected' => S.tr('已拒绝'),
        'removed' => S.tr('已下架'),
        _ => S.tr('待审核'),
      };

  String _areaLabel(String area) => switch (area) {
        'textbook' => S.tr('教材 PDF'),
        'exam' => S.tr('试卷 + 答案'),
        'exam_paper' => S.tr('试卷'),
        'answer' => S.tr('答案'),
        _ => area,
      };

  String _kindLabel(String kind) => switch (kind) {
        'textbook' => S.tr('教材'),
        'exam_paper' => S.tr('试卷'),
        'answer' => S.tr('答案'),
        _ => kind,
      };

  String _fmtBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)}MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)}KB';
    return '${bytes}B';
  }
}
