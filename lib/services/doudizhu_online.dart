import '../models/doudizhu_room.dart';
import 'control_api.dart';
import 'control_service.dart';

class DoudizhuOnlineRoom {
  const DoudizhuOnlineRoom({
    required this.code,
    required this.hostName,
    required this.players,
    required this.official,
    required this.joined,
    required this.canJoin,
    required this.phase,
  });

  final String code;
  final String hostName;
  final int players;
  final bool official;
  final bool joined;
  final bool canJoin;
  final DoudizhuPhase phase;

  factory DoudizhuOnlineRoom.fromJson(Map<String, dynamic> json) =>
      DoudizhuOnlineRoom(
        code: json['code'] as String,
        hostName: json['hostName'] as String,
        players: json['players'] as int,
        official: json['official'] as bool,
        joined: json['joined'] as bool,
        canJoin: json['canJoin'] as bool,
        phase: DoudizhuPhase.values.byName(json['phase'] as String),
      );
}

class DoudizhuOnlinePeer implements DoudizhuPeer {
  const DoudizhuOnlinePeer._(this.code);

  final String code;
  static const _rooms = '/api/v1/doudizhu/rooms';
  static final _codePattern = RegExp(r'^(?:OFFICIAL|[2-9A-HJ-NP-Z]{8})$');

  static Future<List<DoudizhuOnlineRoom>> lobby() async {
    await ControlService.ensureDevice();
    final data = await _request(_rooms);
    return [
      for (final room in data['rooms'] as List)
        DoudizhuOnlineRoom.fromJson(room as Map<String, dynamic>),
    ];
  }

  static Future<(DoudizhuOnlinePeer, DoudizhuState)> connect(
    String name, {
    String? roomCode,
  }) async {
    if (roomCode != null && !_codePattern.hasMatch(roomCode)) {
      throw const DoudizhuRoomError('room_not_found');
    }
    await ControlService.ensureDevice();
    final data = await _request(
      roomCode == null ? _rooms : '$_rooms/$roomCode/join',
      {'name': name},
    );
    final assigned = data['code'];
    if (assigned is! String || !_codePattern.hasMatch(assigned)) {
      throw const DoudizhuRoomError('online_unavailable');
    }
    return (DoudizhuOnlinePeer._(assigned), _state(data));
  }

  static DoudizhuState _state(Map<String, dynamic> data) {
    final state = data['room'];
    if (state is! Map<String, dynamic>) {
      throw const DoudizhuRoomError('online_unavailable');
    }
    return DoudizhuState.fromJson(state);
  }

  @override
  Future<DoudizhuState> send(
    String action, {
    int? version,
    int? bid,
    List<int>? cards,
  }) async {
    final data = action == 'state'
        ? await _request('$_rooms/$code')
        : await _request('$_rooms/$code/$action', {
            'version': version,
            if (bid != null) 'bid': bid,
            if (cards != null) 'cards': cards,
          });
    return _state(data);
  }

  @override
  Future<void> leave() async {
    await _request('$_rooms/$code/leave', const {});
  }

  @override
  void close() {}

  static Future<Map<String, dynamic>> _request(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final reply = ControlReply();
    final data = body == null
        ? await ControlApi.getJson(path, reply: reply)
        : await ControlApi.postJson(path, body, reply: reply);
    if (data == null) {
      final code = reply.code;
      throw DoudizhuRoomError(
        code == null || code == 'error' ? 'online_unavailable' : code,
      );
    }
    return data;
  }
}
