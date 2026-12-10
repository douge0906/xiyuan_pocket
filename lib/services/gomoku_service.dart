import '../models/gomoku.dart';
import 'control_api.dart';
import 'control_service.dart';

/// 一次五子棋联机请求的结果。
class GomokuReply {
  const GomokuReply({
    required this.ok,
    this.data,
    this.message = '',
    this.code,
  });

  final bool ok;
  final Map<String, dynamic>? data;

  /// 失败时可直接展示的中文说明。
  final String message;

  /// 服务端或本地错误码（`room_not_found` / `wrong_password` 等）。
  final String? code;

  GomokuRoom? get room {
    final room = data?['room'];
    if (room is Map) return GomokuRoom.fromJson(Map<String, dynamic>.from(room));
    return null;
  }
}

/// 五子棋联机服务：房间、大厅、对局。
///
/// 网络仍走 [ControlApi]（唯一出口）：设备令牌、401 自愈、超时都在那一层，
/// 这里只负责路径、参数和把错误码翻译成能看懂的提示。
class GomokuService {
  GomokuService._();

  static const String basePath = '/api/v1/gomoku';

  static Future<GomokuReply> status() => _get('/status');

  static Future<GomokuReply> lobby() => _get('/rooms');

  static Future<GomokuReply> createRoom({
    required String nickname,
    required String name,
    String password = '',
  }) {
    return _post('/rooms', {
      'nickname': nickname,
      'name': name,
      'password': password,
    });
  }

  static Future<GomokuReply> joinRoom(
    String code, {
    required String nickname,
    String password = '',
  }) {
    return _post('/rooms/$code/join', {
      'nickname': nickname,
      'password': password,
    });
  }

  static Future<GomokuReply> room(String code) => _get('/rooms/$code');

  static Future<GomokuReply> setReady(String code, bool ready) {
    return _post('/rooms/$code/ready', {'ready': ready});
  }

  static Future<GomokuReply> start(String code) {
    return _post('/rooms/$code/start', const {});
  }

  static Future<GomokuReply> move(String code, int x, int y) {
    return _post('/rooms/$code/move', {'x': x, 'y': y});
  }

  static Future<GomokuReply> restart(String code) {
    return _post('/rooms/$code/restart', const {});
  }

  static Future<GomokuReply> leave(String code) {
    return _post('/rooms/$code/leave', const {});
  }

  static Future<GomokuReply> _get(String path) async {
    // 设备令牌是控制端身份：没有就先登记（已登录时才会真的发请求）。
    await ControlService.ensureDevice();
    final reply = ControlReply();
    await ControlApi.getJson('$basePath$path', reply: reply);
    return _toReply(reply);
  }

  static Future<GomokuReply> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    await ControlService.ensureDevice();
    final reply = ControlReply();
    await ControlApi.postJson('$basePath$path', body, reply: reply);
    return _toReply(reply);
  }

  static GomokuReply _toReply(ControlReply reply) {
    if (reply.ok) return GomokuReply(ok: true, data: reply.data);
    final message = reply.message?.trim();
    if (message != null && message.isNotEmpty) {
      return GomokuReply(ok: false, message: message, code: reply.code);
    }
    return GomokuReply(
      ok: false,
      code: reply.code,
      message: switch (reply.code) {
        'control_disabled' => '联机服务未配置',
        'not_logged_in' => '请先登录掌上锡院账号',
        'network_error' => '网络连接失败，请稍后重试',
        'room_not_found' => '房间不存在或已解散',
        'room_full' => '房间已满',
        'password_required' => '该房间需要密码',
        'wrong_password' => '房间密码不正确',
        'room_started' => '对局已经开始',
        'need_players' => '还需要一位对手',
        'not_ready' => '有玩家尚未准备',
        'not_host' => '只有房主可以操作',
        'not_in_room' => '你不在这个房间里',
        'not_playing' => '对局尚未开始',
        'not_your_turn' => '还没轮到你',
        'cell_taken' => '这个位置已经有棋子了',
        'invalid_move' => '落子位置不合法',
        _ => '操作失败，请稍后重试',
      },
    );
  }
}
