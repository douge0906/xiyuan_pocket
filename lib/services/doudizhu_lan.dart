import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/doudizhu_room.dart';

class DoudizhuInvite {
  const DoudizhuInvite(this.address, this.port, this.code);
  final InternetAddress address;
  final int port;
  final String code;

  static final _syntax =
      RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3}):(\d{1,5})/([A-Z2-9]{6})$');

  static DoudizhuInvite? parse(String text) {
    final match = _syntax.firstMatch(text.trim().toUpperCase());
    if (match == null) return null;
    final address = InternetAddress.tryParse(match[1]!);
    final port = int.parse(match[2]!);
    if (address == null ||
        !_isLanIPv4(address) ||
        port < 1024 ||
        port > 65535) {
      return null;
    }
    return DoudizhuInvite(address, port, match[3]!);
  }

  @override
  String toString() => '${address.address}:$port/$code';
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

class DoudizhuLanHost {
  DoudizhuLanHost._(this._server, this._room, this.invites, this.peer);

  final HttpServer _server;
  final DoudizhuRoom _room;
  final List<DoudizhuInvite> invites;
  final DoudizhuLanPeer peer;

  static Future<DoudizhuLanHost> create(
    String name, {
    InternetAddress? bindAddress,
  }) async {
    final room = DoudizhuRoom(name);
    final addresses =
        bindAddress == null ? await _localAddresses() : [bindAddress];
    if (addresses.isEmpty) throw const DoudizhuRoomError('no_address');
    final server =
        await HttpServer.bind(bindAddress ?? InternetAddress.anyIPv4, 0);
    final random = Random.secure();
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final code =
        List.generate(6, (_) => alphabet[random.nextInt(alphabet.length)])
            .join();
    final invites = [
      for (final address in addresses)
        DoudizhuInvite(address, server.port, code),
    ];
    final peer = DoudizhuLanPeer._(DoudizhuInvite(
      bindAddress ?? InternetAddress.loopbackIPv4,
      server.port,
      code,
    ))
      .._token = room.hostToken;
    final host = DoudizhuLanHost._(server, room, invites, peer);
    server.listen(host._handle);
    return host;
  }

  static Future<List<InternetAddress>> _localAddresses() async {
    final interfaces = [
      ...await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLinkLocal: true),
    ];
    final wifi = RegExp(r'^(wlan|swlan|wifi|ap|eth)', caseSensitive: false);
    final cellular =
        RegExp(r'^(rmnet|ccmni|wwan|pdp_ip|clat)', caseSensitive: false);
    interfaces.sort((a, b) =>
        (wifi.hasMatch(b.name) ? 1 : 0) - (wifi.hasMatch(a.name) ? 1 : 0));
    final addresses = {
      for (final adapter in interfaces)
        if (!cellular.hasMatch(adapter.name))
          for (final address in adapter.addresses)
            if (!address.isLoopback && _isLanIPv4(address)) address,
    };
    // A disconnected Wi-Fi adapter can retain a link-local address.
    // Prefer usable Wi-Fi/Ethernet and hotspot addresses in the invite list.
    return [
      ...addresses.where((address) => !address.isLinkLocal),
      ...addresses.where((address) => address.isLinkLocal),
    ];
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
        if (input['code'] != invites.first.code) {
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
    peer.close();
    await _server.close(force: true);
  }
}

class DoudizhuLanPeer implements DoudizhuPeer {
  DoudizhuLanPeer._(this._invite) {
    _client.connectionTimeout = _requestTimeout;
    _client.findProxy = (_) => 'DIRECT';
  }

  final DoudizhuInvite _invite;
  final _client = HttpClient();
  String? _token;

  static Future<(DoudizhuLanPeer, DoudizhuState)> join(
    DoudizhuInvite invite,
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
