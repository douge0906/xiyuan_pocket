import 'package:flutter/material.dart';

import '../../models/gomoku.dart';
import '../../services/app_locale.dart';
import '../../services/auth_gate.dart';
import '../../services/gomoku_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import 'gomoku_room_page.dart';

/// 多人联机入口：先做服务器检测，再进大厅。
class GomokuOnlinePage extends StatefulWidget {
  const GomokuOnlinePage({super.key});

  @override
  State<GomokuOnlinePage> createState() => _GomokuOnlinePageState();
}

class _GomokuOnlinePageState extends State<GomokuOnlinePage> {
  bool _loading = true;
  bool _refreshing = false;
  bool _needLogin = false;
  String? _error;
  String? _lobbyError;
  Map<String, dynamic>? _status;
  List<GomokuLobbyRoom> _rooms = const [];

  String _nickname = '锡院玩家';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _needLogin = false;
      _error = null;
      _lobbyError = null;
    });
    if (!await AuthGate.isLoggedIn()) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _needLogin = true;
      });
      return;
    }
    final status = await GomokuService.status();
    if (!mounted) return;
    if (!status.ok) {
      setState(() {
        _loading = false;
        _error = status.message;
      });
      return;
    }
    final lobby = await GomokuService.lobby();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _status = status.data;
      _rooms = _parseRooms(lobby);
      _lobbyError = lobby.ok ? null : lobby.message;
    });
  }

  Future<void> _refreshLobby() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final lobby = await GomokuService.lobby();
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _rooms = _parseRooms(lobby);
      _lobbyError = lobby.ok ? null : lobby.message;
    });
  }

  List<GomokuLobbyRoom> _parseRooms(GomokuReply reply) {
    final items = reply.data?['rooms'];
    if (items is! List) return const [];
    return [
      for (final item in items)
        if (item is Map)
          GomokuLobbyRoom.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  Future<void> _createRoom() async {
    final input = await _showCreateDialog();
    if (input == null || !mounted) return;
    _nickname = input.nickname;
    final reply = await GomokuService.createRoom(
      nickname: input.nickname,
      name: input.name,
      password: input.password,
    );
    if (!mounted) return;
    final room = reply.room;
    if (!reply.ok || room == null) {
      _snack(reply.message);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => GomokuRoomPage(code: room.code)),
    );
    if (mounted) await _refreshLobby();
  }

  Future<void> _joinRoom({String? code}) async {
    final input = await _showJoinDialog(code: code);
    if (input == null || !mounted) return;
    _nickname = input.nickname;
    final reply = await GomokuService.joinRoom(
      input.code,
      nickname: input.nickname,
      password: input.password,
    );
    if (!mounted) return;
    final room = reply.room;
    if (!reply.ok || room == null) {
      _snack(reply.message);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => GomokuRoomPage(code: room.code)),
    );
    if (mounted) await _refreshLobby();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<({String nickname, String name, String password})?>
      _showCreateDialog() {
    final nickname = TextEditingController(text: _nickname);
    final name = TextEditingController(text: '$_nickname的房间');
    final password = TextEditingController();
    return showDialog<({String nickname, String name, String password})>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.tr('开房间')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nickname,
                maxLength: 12,
                decoration: InputDecoration(labelText: S.tr('昵称')),
              ),
              TextField(
                controller: name,
                maxLength: 20,
                decoration: InputDecoration(labelText: S.tr('房间名')),
              ),
              TextField(
                controller: password,
                maxLength: 64,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: S.tr('房间密码（可选）'),
                  hintText: S.tr('留空表示不设密码'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(S.tr('取消')),
          ),
          FilledButton(
            onPressed: () {
              final nick = nickname.text.trim();
              if (nick.isEmpty) return;
              Navigator.of(context).pop((
                nickname: nick,
                name: name.text.trim(),
                password: password.text.trim(),
              ));
            },
            child: Text(S.tr('创建')),
          ),
        ],
      ),
    );
  }

  Future<({String code, String nickname, String password})?>
      _showJoinDialog({String? code}) {
    final codeController = TextEditingController(text: code ?? '');
    final nickname = TextEditingController(text: _nickname);
    final password = TextEditingController();
    return showDialog<({String code, String nickname, String password})>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.tr('加入房间')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeController,
                maxLength: 6,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(labelText: S.tr('房间码')),
              ),
              TextField(
                controller: nickname,
                maxLength: 12,
                decoration: InputDecoration(labelText: S.tr('昵称')),
              ),
              TextField(
                controller: password,
                maxLength: 64,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: S.tr('房间密码（没有就留空）'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(S.tr('取消')),
          ),
          FilledButton(
            onPressed: () {
              final roomCode = codeController.text.trim().toUpperCase();
              final nick = nickname.text.trim();
              if (roomCode.length != 6 || nick.isEmpty) return;
              Navigator.of(context).pop((
                code: roomCode,
                nickname: nick,
                password: password.text.trim(),
              ));
            },
            child: Text(S.tr('加入')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldColor,
      appBar: AppBar(
        centerTitle: true,
        title: Text(S.tr('多人联机')),
        actions: [
          IconButton(
            tooltip: S.tr('刷新'),
            onPressed: _loading ? null : _load,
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
    return RefreshIndicator(
      onRefresh: _refreshLobby,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
        children: [
          _statusCard(context),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _createRoom,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(S.tr('开房间')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _joinRoom(),
                  icon: const Icon(Icons.login_rounded, size: 18),
                  label: Text(S.tr('加入房间')),
                ),
              ),
            ],
          ),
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
              TextButton(
                onPressed: _refreshLobby,
                child: Text(S.tr('刷新')),
              ),
            ],
          ),
          if (_lobbyError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _lobbyError!,
                style: TextStyle(fontSize: 12, color: context.dangerColor),
              ),
            ),
          if (_rooms.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Column(
                children: [
                  Icon(Icons.meeting_room_outlined,
                      size: 38, color: context.textTertiary),
                  const SizedBox(height: 10),
                  Text(
                    S.tr('大厅里还没有房间'),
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
                onTap: () => _joinRoom(code: room.code),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _statusCard(BuildContext context) {
    final online = _status?['online'] != false;
    final lobbyCount = (_status?['lobbyRooms'] as num?)?.toInt() ?? _rooms.length;
    final playing = (_status?['playingRooms'] as num?)?.toInt() ?? 0;
    return AppCard(
      radius: AppTheme.radiusLg,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online ? context.successColor : context.dangerColor,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            online ? S.tr('服务器在线') : S.tr('服务器不可用'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.textPrimary,
            ),
          ),
          const Spacer(),
          Text(
            S.trArgs('大厅 {a} 间 · 对局中 {b} 间',
                {'a': lobbyCount, 'b': playing}),
            style: TextStyle(fontSize: 12, color: context.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({required this.room, required this.onTap});

  final GomokuLobbyRoom room;
  final VoidCallback onTap;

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
                  child: const Icon(Icons.grid_4x4_rounded, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.name.isEmpty
                            ? S.trArgs('房间 {code}', {'code': room.code})
                            : room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        S.trArgs('房主 {host} · {n}/{cap} 人', {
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
                    room.code,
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
