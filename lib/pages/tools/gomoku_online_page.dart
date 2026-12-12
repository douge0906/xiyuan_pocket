import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/gomoku.dart';
import '../../services/app_locale.dart';
import '../../services/auth_gate.dart';
import '../../services/gomoku_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../widgets/gomoku_actions.dart';
import '../../widgets/entry_dialog.dart';
import 'gomoku_room_page.dart';

/// 多人联机入口：先做服务器检测，再进大厅。
class GomokuOnlinePage extends StatefulWidget {
  const GomokuOnlinePage({super.key, this.service = const GomokuService()});

  final GomokuService service;

  @override
  State<GomokuOnlinePage> createState() => _GomokuOnlinePageState();
}

class _GomokuOnlinePageState extends State<GomokuOnlinePage>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;
  bool _loading = true;
  bool _refreshing = false;
  bool _needLogin = false;
  String? _error;
  String? _lobbyError;
  Map<String, dynamic>? _status;
  List<GomokuLobbyRoom> _rooms = const [];
  GomokuLobbyRoom? _officialRoom;

  bool _openingRoom = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer =
        Timer.periodic(const Duration(seconds: 10), (_) => _refreshIfVisible());
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _refreshIfVisible();
  }

  void _refreshIfVisible() {
    if (!_foreground ||
        _openingRoom ||
        _loading ||
        _needLogin ||
        _error != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    unawaited(_refreshLobby());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _needLogin = false;
      _error = null;
      _lobbyError = null;
    });
    try {
      if (!await AuthGate.isLoggedIn()) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _needLogin = true;
        });
        return;
      }
      final status = await widget.service.status();
      if (!mounted) return;
      if (!status.ok) {
        setState(() {
          _loading = false;
          _error = status.message;
        });
        return;
      }
      final lobby = await widget.service.lobby();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = status.data;
        _updateRooms(lobby);
        _lobbyError = lobby.ok ? null : lobby.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = S.tr('连接失败，请重试');
        });
      }
    }
  }

  Future<void> _refreshLobby() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final lobby = await widget.service.lobby();
      if (!mounted) return;
      setState(() {
        if (lobby.ok) _updateRooms(lobby);
        _lobbyError = lobby.ok ? null : lobby.message;
      });
    } catch (_) {
      if (mounted) setState(() => _lobbyError = S.tr('连接失败，请重试'));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _updateRooms(GomokuReply reply) {
    if (reply.data?['playingRooms'] is num) {
      _status = {...?_status, 'playingRooms': reply.data!['playingRooms']};
    }
    final official = reply.data?['officialRoom'];
    _officialRoom = official is Map<String, dynamic>
        ? GomokuLobbyRoom.fromJson(official)
        : null;
    final items = reply.data?['rooms'];
    _rooms = [
      if (items is List)
        for (final item in items)
          if (item is Map<String, dynamic>) GomokuLobbyRoom.fromJson(item),
    ];
  }

  Future<void> _openRoom({
    required bool create,
    String? code,
    bool official = false,
  }) async {
    if (_openingRoom) return;
    _openingRoom = true;
    try {
      GomokuRoom? result;
      if (official && _officialRoom?.joined == true && code != null) {
        final snapshot = await widget.service.room(code);
        if (!mounted) return;
        result = snapshot.room;
        if (result == null) {
          await _refreshLobby();
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(S.tr('未能进入房间，请重试'))));
          }
          return;
        }
      } else {
        result = await showDialog<GomokuRoom>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _RoomEntryDialog(
            service: widget.service,
            create: create,
            initialCode: code,
            official: official,
          ),
        );
      }
      final room = result;
      if (room == null || !mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GomokuRoomPage(
            code: room.code,
            service: widget.service,
            initialRoom: room,
          ),
        ),
      );
      if (mounted) await _refreshLobby();
    } catch (_) {
      if (mounted) setState(() => _lobbyError = S.tr('连接失败，请重试'));
    } finally {
      _openingRoom = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StyledPageScaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(S.tr('多人联机')),
        actions: [
          IconButton(
            tooltip: S.tr('刷新'),
            onPressed: _loading || _refreshing
                ? null
                : _needLogin || _error != null
                    ? _load
                    : _refreshLobby,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(height: 14),
            Text(
              S.tr('正在连接服务器…'),
              style: TextStyle(color: context.textSecondary),
            ),
          ],
        ),
      );
    }
    if (_needLogin) {
      return _MessageCard(
        icon: Icons.lock_outline_rounded,
        title: S.tr('需要先登录'),
        message: S.tr('多人联机使用掌上锡院账号身份。请先到「我的」页登录，再回来重试。'),
        actionLabel: S.tr('重试'),
        onAction: _load,
      );
    }
    if (_error != null) {
      return _MessageCard(
        icon: Icons.cloud_off_rounded,
        title: S.tr('服务器连接失败'),
        message: _error!,
        actionLabel: S.tr('重试'),
        onAction: _load,
      );
    }
    final official = _officialRoom;
    return RefreshIndicator(
      onRefresh: _refreshLobby,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
        children: [
          _statusCard(context),
          const SizedBox(height: 14),
          _roomActions(context),
          if (official != null) ...[
            const SizedBox(height: 14),
            _RoomTile(
              room: official,
              official: true,
              onTap: official.full && !official.joined
                  ? null
                  : () => _openRoom(
                      create: false, code: official.code, official: true),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  S.tr('房间大厅'),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ),
                ),
              ),
              if (_refreshing)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_lobbyError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _lobbyError!,
                style: TextStyle(fontSize: 12, color: context.dangerColor),
              ),
            ),
          if (_rooms.isEmpty && _lobbyError == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Column(
                children: [
                  Icon(Icons.meeting_room_outlined,
                      size: 38, color: context.textTertiary),
                  const SizedBox(height: 10),
                  Text(
                    S.tr(official == null ? '大厅里还没有房间' : '暂无其他房间'),
                    style: TextStyle(color: context.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    S.tr('开一间，等朋友用房间码进来'),
                    style: TextStyle(
                      fontSize: 12,
                      color: context.textTertiary,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final room in _rooms) ...[
              _RoomTile(
                room: room,
                onTap: () => _openRoom(create: false, code: room.code),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _roomActions(BuildContext context) {
    final create = FilledButton.icon(
      style: GomokuActions.style,
      onPressed: () => _openRoom(create: true),
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(S.tr('开房间')),
    );
    final join = OutlinedButton.icon(
      style: GomokuActions.style,
      onPressed: () => _openRoom(create: false),
      icon: const Icon(Icons.login_rounded, size: 18),
      label: Text(S.tr('加入房间')),
    );
    return GomokuActions(first: create, second: join);
  }

  Widget _statusCard(BuildContext context) {
    final online = _lobbyError == null && _status?['online'] != false;
    final lobbyCount =
        _rooms.length + (_officialRoom?.status == 'waiting' ? 1 : 0);
    final playing = (_status?['playingRooms'] as num?)?.toInt() ?? 0;
    return AppCard(
      radius: AppTheme.radiusLg,
      padding: const EdgeInsets.all(14),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle,
                  size: 9,
                  color: online ? context.successColor : context.dangerColor),
              const SizedBox(width: 8),
              Text(
                online ? S.tr('服务器在线') : S.tr('服务器不可用'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.textPrimary,
                ),
              ),
            ],
          ),
          Text(
            S.trArgs('大厅 {a} 间 · 对局中 {b} 间', {'a': lobbyCount, 'b': playing}),
            style: TextStyle(fontSize: 12, color: context.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _RoomEntryDialog extends StatefulWidget {
  const _RoomEntryDialog({
    required this.service,
    required this.create,
    this.initialCode,
    this.official = false,
  });

  final GomokuService service;
  final bool create;
  final String? initialCode;
  final bool official;

  @override
  State<_RoomEntryDialog> createState() => _RoomEntryDialogState();
}

class _RoomEntryDialogState extends State<_RoomEntryDialog> {
  late final _code = TextEditingController(text: widget.initialCode);
  final _nickname = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _showPassword = false;

  @override
  void dispose() {
    _code.dispose();
    _nickname.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final code = _code.text.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (!widget.create && !RegExp(r'^[A-Z2-9]{6}$').hasMatch(code)) {
      setState(() => _error = S.tr('请输入 6 位房间码'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final nickname = _nickname.text.trim();
      final password = _password.text.trim();
      final reply = widget.create
          ? await widget.service.createRoom(
              nickname: nickname, name: _name.text.trim(), password: password)
          : await widget.service
              .joinRoom(code, nickname: nickname, password: password);
      if (!mounted) return;
      final room = reply.room;
      if (reply.ok && room != null) {
        Navigator.of(context).pop(room);
        return;
      }
      setState(() => _error =
          reply.message.isEmpty ? S.tr('未能进入房间，请重试') : S.tr(reply.message));
    } catch (_) {
      if (mounted) setState(() => _error = S.tr('未能进入房间，请重试'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String hint, IconData icon,
      {int? maxLength}) {
    return TextField(
      controller: controller,
      enabled: !_busy,
      maxLength: maxLength,
      textInputAction:
          widget.official ? TextInputAction.done : TextInputAction.next,
      onSubmitted: widget.official ? (_) => _submit() : null,
      decoration: EntryDialog.field(context, S.tr(hint), icon: icon)
          .copyWith(counterText: ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: EntryDialog(
        title: S.tr(widget.official
            ? '官方公开房间'
            : widget.create
                ? '开房间'
                : '加入房间'),
        action: S.tr(widget.create ? '创建' : '加入'),
        busy: _busy,
        onSave: _submit,
        error: _error,
        children: [
          if (!widget.create && !widget.official) ...[
            TextField(
              controller: _code,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              decoration: EntryDialog.field(context, S.tr('6 位房间码'),
                  icon: Icons.tag_rounded),
            ),
            const SizedBox(height: 10),
          ],
          _field(_nickname, '昵称（选填）', Icons.person_outline_rounded,
              maxLength: 12),
          if (widget.create) ...[
            const SizedBox(height: 10),
            _field(_name, '房间名（选填）', Icons.meeting_room_outlined,
                maxLength: 20),
          ],
          if (!widget.official) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _password,
              enabled: !_busy,
              obscureText: !_showPassword,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 64,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: EntryDialog.field(context, S.tr('房间密码（可选）'),
                      icon: Icons.lock_outline_rounded)
                  .copyWith(
                counterText: '',
                suffixIcon: IconButton(
                  tooltip: S.tr(_showPassword ? '隐藏密码' : '显示密码'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _showPassword = !_showPassword),
                  icon: Icon(_showPassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile(
      {required this.room, required this.onTap, this.official = false});

  final GomokuLobbyRoom room;
  final VoidCallback? onTap;
  final bool official;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppTheme.radiusLg,
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: context.iconTintBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  child: Icon(
                      official ? Icons.public_rounded : Icons.grid_4x4_rounded,
                      size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        official
                            ? S.tr('官方公开房间')
                            : room.name.isEmpty
                                ? S.trArgs('房间 {code}', {'code': room.code})
                                : room.name,
                        maxLines: official ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        official
                            ? S.trArgs('无需密码 · {n}/{cap} 人', {
                                'n': room.players,
                                'cap': room.capacity,
                              })
                            : S.trArgs('房主 {host} · {n}/{cap} 人', {
                                'host': room.host,
                                'n': room.players,
                                'cap': room.capacity,
                              }),
                        style: TextStyle(
                          fontSize: 12,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (room.hasPassword)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(Icons.lock_rounded,
                        size: 14, color: context.textTertiary),
                  ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.subtleFill,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    official && room.joined
                        ? S.tr('返回房间')
                        : official && room.full
                            ? S.tr(room.status == 'playing' ? '对局中' : '房间已满')
                            : room.code,
                    style: TextStyle(
                      fontSize: 12,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: context.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: AppCard(
          radius: AppTheme.radiusLg,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: context.textTertiary),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(actionLabel)),
            ],
          ),
        ),
      ),
    );
  }
}
