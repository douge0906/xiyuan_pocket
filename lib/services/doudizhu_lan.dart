import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/doudizhu_room.dart';

typedef _LanEndpoint = ({InternetAddress address, int port, String code});

class DoudizhuLanRoom {
  const DoudizhuLanRoom._(this.hostName, this.players, this._endpoint);

  final String hostName;
  final int players;
  final _LanEndpoint _endpoint;

  Future<(DoudizhuLanPeer, DoudizhuState)> join(String name) =>
      DoudizhuLanPeer._join(_endpoint, name);

  static Future<List<DoudizhuLanRoom>> discover({
    InternetAddress? target,
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final found = <String, DoudizhuLanRoom>{};
    final destination = target ?? InternetAddress('255.255.255.255');
    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var packet = socket.receive();
          packet != null;
          packet = socket.receive()) {
        if (packet.port != _discoveryPort ||
            !_isLanIPv4(packet.address) ||
            packet.data.length > 512) {
          continue;
        }
        try {
          final data = jsonDecode(utf8.decode(packet.data));
          if (data is! Map || data['protocol'] != _discoveryQuery) continue;
          final port = data['port'];
          final code = data['code'];
          final name = data['name'];
          final players = data['players'];
          if (port is! int ||
              port < 1024 ||
              port > 65535 ||
              code is! String ||
              !_lanCode.hasMatch(code) ||
              name is! String ||
              name.isEmpty ||
              name.runes.length > 12 ||
              players is! int ||
              players < 1 ||
              players > 2) {
            continue;
          }
          found[code] = DoudizhuLanRoom._(
              name, players, (address: packet.address, port: port, code: code));
        } on FormatException {
          continue;
        }
      }
    });
    try {
      socket.broadcastEnabled = true;
      final query = utf8.encode(_discoveryQuery);
      for (var retry = 0; retry < 2; retry++) {
        socket.send(query, destination, _discoveryPort);
        await Future<void>.delayed(const Duration(milliseconds: 320));
      }
      return found.values.toList();
    } finally {
      await subscription.cancel();
      socket.close();
    }
  }
}

bool _isLanIPv4(InternetAddress address) {
  if (address.type != InternetAddressType.IPv4) return false;
  final [a, b, _, _] = address.rawAddress.toList();
  return a == 10 ||
      a == 127 ||
      (a == 192 && b == 168) ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 169 && b == 254) ||
      (a == 100 && b >= 64 && b <= 127);
}

const _endpoint = '/doudizhu/v1';
const _requestTimeout = Duration(seconds: 4);
const _discoveryPort = 34897;
const _discoveryQuery = 'xiyuan.doudizhu.lobby.v1';
final _lanCode = RegExp(r'^[A-Z2-9]{6}$');

class DoudizhuLanHost {
  DoudizhuLanHost._(
      this._server, this._room, this._code, this._discovery, this.peer);

  final HttpServer _server;
  final DoudizhuRoom _room;
  final String _code;
  final RawDatagramSocket _discovery;
  final DoudizhuLanPeer peer;

  static Future<DoudizhuLanHost> create(
    String name, {
    InternetAddress? bindAddress,
  }) async {
    final room = DoudizhuRoom(name);
    if (bindAddress == null && !await _hasLocalAddress()) {
      throw const DoudizhuRoomError('no_address');
    }
    final address = bindAddress ?? InternetAddress.anyIPv4;
    final server = await HttpServer.bind(address, 0);
    final RawDatagramSocket discovery;
    try {
      discovery = await RawDatagramSocket.bind(address, _discoveryPort,
          reuseAddress: false);
    } catch (_) {
      await server.close(force: true);
      rethrow;
    }
    final random = Random.secure();
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final code =
        List.generate(6, (_) => alphabet[random.nextInt(alphabet.length)])
            .join();
    final peer = DoudizhuLanPeer._((
      address: bindAddress ?? InternetAddress.loopbackIPv4,
      port: server.port,
      code: code,
    ))
      .._token = room.hostToken;
    final host = DoudizhuLanHost._(server, room, code, discovery, peer);
    server.listen(host._handle);
    discovery.listen(host._advertise);
    return host;
  }

  static Future<bool> _hasLocalAddress() async {
    final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLinkLocal: true);
    final cellular =
        RegExp(r'^(rmnet|ccmni|wwan|pdp_ip|clat)', caseSensitive: false);
    return interfaces.any((adapter) =>
        !cellular.hasMatch(adapter.name) &&
        adapter.addresses
            .any((address) => !address.isLoopback && _isLanIPv4(address)));
  }

  void _advertise(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    for (var packet = _discovery.receive();
        packet != null;
        packet = _discovery.receive()) {
      if (packet.data.length != _discoveryQuery.length ||
          !_isLanIPv4(packet.address) ||
          ascii.decode(packet.data, allowInvalid: true) != _discoveryQuery) {
        continue;
      }
      final state =
          DoudizhuState.fromJson(_room.call(_room.hostToken, 'state'));
      final count = state.players.whereType<DoudizhuSeat>().length;
      if (state.phase != DoudizhuPhase.lobby || count == 3) continue;
      _discovery.send(
          utf8.encode(jsonEncode({
            'protocol': _discoveryQuery,
            'port': _server.port,
            'code': _code,
            'name': state.players.first!.name,
            'players': count,
          })),
          packet.address,
          packet.port);
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    Map<String, dynamic> reply;
    try {
      final remote = request.connectionInfo?.remoteAddress;
      if (request.method != 'POST' ||
          request.uri.path != _endpoint ||
          remote == null ||
          !_isLanIPv4(remote)) {
        response.statusCode = HttpStatus.notFound;
        throw const DoudizhuRoomError('unsupported');
      }
      final input = await _readJson(request, 4096).timeout(_requestTimeout);
      final action = input['action'];
      if (action is! String) throw const DoudizhuRoomError('bad_request');
      if (action == 'join') {
        if (input['code'] != _code) {
          throw const DoudizhuRoomError('invite');
        }
        reply = _room.join(input['name'] as String? ?? '');
      } else {
        final token = input['token'] as String? ?? '';
        reply = _room.call(
          token,
          action,
          version: input['version'] as int?,
          bid: input['bid'] as int?,
          cards: input['cards'] == null
              ? null
              : List<int>.from(input['cards'] as List),
        );
      }
    } on DoudizhuRoomError catch (error) {
      reply = {'error': error.code};
    } catch (_) {
      response.statusCode = HttpStatus.badRequest;
      reply = {'error': 'bad_request'};
    }
    try {
      response.write(jsonEncode(reply));
      await response.close();
    } catch (_) {
      // A peer can disconnect between applying an action and reading the reply.
    }
  }

  Future<void> close() async {
    _discovery.close();
    peer.close();
    await _server.close(force: true);
  }
}

class DoudizhuLanPeer implements DoudizhuPeer {
  DoudizhuLanPeer._(this._invite) {
    _client.connectionTimeout = _requestTimeout;
    _client.findProxy = (_) => 'DIRECT';
  }

  final _LanEndpoint _invite;
  final _client = HttpClient();
  String? _token;

  static Future<(DoudizhuLanPeer, DoudizhuState)> _join(
    _LanEndpoint invite,
    String name,
  ) async {
    final peer = DoudizhuLanPeer._(invite);
    try {
      final reply = await peer
          ._post({'action': 'join', 'code': invite.code, 'name': name});
      peer._token = reply['token'] as String;
      return (
        peer,
        DoudizhuState.fromJson(reply['room'] as Map<String, dynamic>)
      );
    } catch (_) {
      peer.close();
      rethrow;
    }
  }

  @override
  Future<DoudizhuState> send(
    String action, {
    int? version,
    int? bid,
    List<int>? cards,
  }) async {
    final data = await _post({
      'action': action,
      'token': _token,
      if (version != null) 'version': version,
      if (bid != null) 'bid': bid,
      if (cards != null) 'cards': cards,
    });
    return DoudizhuState.fromJson(data);
  }

  @override
  Future<void> leave() async {
    await _post({'action': 'leave', 'token': _token});
  }

  Future<Map<String, dynamic>> _post(Map<String, dynamic> json) =>
      _exchange(json).timeout(_requestTimeout);

  Future<Map<String, dynamic>> _exchange(Map<String, dynamic> json) async {
    final address = _invite.address;
    if (!_isLanIPv4(address)) throw const DoudizhuRoomError('invite');
    final uri = Uri(
        scheme: 'http',
        host: address.address,
        port: _invite.port,
        path: _endpoint);
    final request = await _client.postUrl(uri);
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(json));
    final response = await request.close();
    final reply = await _readJson(response, 8192);
    if (reply['error'] case final String code) throw DoudizhuRoomError(code);
    if (response.statusCode != 200) {
      throw const DoudizhuRoomError('bad_request');
    }
    return reply;
  }

  @override
  void close() => _client.close(force: true);
}

Future<Map<String, dynamic>> _readJson(
    Stream<List<int>> stream, int limit) async {
  final bytes = <int>[];
  await for (final chunk in stream) {
    if (bytes.length + chunk.length > limit) {
      throw const DoudizhuRoomError('bad_request');
    }
    bytes.addAll(chunk);
  }
  final value = jsonDecode(utf8.decode(bytes));
  if (value is! Map<String, dynamic>) {
    throw const DoudizhuRoomError('bad_request');
  }
  return value;
}
