import '../models/doudizhu_room.dart';
import 'control_api.dart';
import 'control_service.dart';

class DoudizhuOnlinePeer implements DoudizhuPeer {
  const DoudizhuOnlinePeer._(this.code);

  final String code;
  static const _rooms = '/api/v1/doudizhu/rooms';
  static final _codePattern = RegExp(r'^[2-9A-HJ-NP-Z]{8}$');

  static String? parseCode(String input) {
    final code = input.trim().toUpperCase();
    return _codePattern.hasMatch(code) ? code : null;
  }

  static Future<(DoudizhuOnlinePeer, DoudizhuState)> connect(
    String name, {
    String? invite,
  }) async {
    final code = invite == null ? null : parseCode(invite);
    if (invite != null && code == null) throw const DoudizhuRoomError('invite');
    await ControlService.ensureDevice();
    final data = await _request(
      code == null ? _rooms : '$_rooms/$code/join',
      {'name': name},
    );
    final assigned = data['code'];
    if (assigned is! String || parseCode(assigned) != assigned) {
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
