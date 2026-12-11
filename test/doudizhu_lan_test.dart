import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/doudizhu_room.dart';
import 'package:xiyuan_pocket/services/doudizhu_lan.dart';

Matcher _error(String code) =>
    throwsA(isA<DoudizhuRoomError>().having((e) => e.code, 'code', code));

void main() {
  test('邀请地址只接受完整的局域网 IPv4、端口和房间码', () {
    expect(DoudizhuInvite.parse(' 192.168.0.4:40123/abc234 ')?.toString(),
        '192.168.0.4:40123/ABC234');
    for (final value in [
      '192.168.0.4:99/ABC234',
      '192.168.0.4:70000/ABC234',
      'https://192.168.0.4:40123/ABC234',
      '8.8.8.8:40123/ABC234',
      '999.168.0.4:40123/ABC234',
    ]) {
      expect(DoudizhuInvite.parse(value), isNull, reason: value);
    }
  });

  test('通过真实 HTTP 开三人桌，验手牌隔离、过期操作、完整结算与重开', () async {
    final host = await DoudizhuLanHost.create('甲',
        bindAddress: InternetAddress.loopbackIPv4);
    addTearDown(host.close);
    final invite = DoudizhuInvite.parse(host.invites.single.toString())!;
    final wrong = DoudizhuInvite(invite.address, invite.port,
        invite.code == 'ZZZZZZ' ? 'YYYYYY' : 'ZZZZZZ');
    await expectLater(DoudizhuLanPeer.join(wrong, '误入'), _error('invite'));
    final (second, secondState) = await DoudizhuLanPeer.join(invite, '乙');
    addTearDown(second.close);
    final (third, thirdState) = await DoudizhuLanPeer.join(invite, '丙');
    addTearDown(third.close);
    await expectLater(DoudizhuLanPeer.join(invite, '丁'), _error('full'));
    final peers = [host.peer, second, third];
    expect([secondState.you, thirdState.you], [1, 2]);

    final stale = await second.send('state');
    await second.send('ready', version: stale.version);
    await expectLater(
        second.send('ready', version: stale.version), _error('stale'));
    final currentThird = await third.send('state');
    await third.send('ready', version: currentThird.version);
    final waiting = await host.peer.send('state');
    var state = await host.peer.send('start', version: waiting.version);
    final dealt = await Future.wait([for (final p in peers) p.send('state')]);
    expect(dealt.map((s) => s.hand.length), [17, 17, 17]);
    final allHands = {for (final s in dealt) ...s.hand};
    expect(allHands, hasLength(51));
    expect(dealt.every((s) => s.bottom.isEmpty), isTrue);
    expect(dealt.map((s) => s.you), [0, 1, 2]);

    final landlord = state.turn!;
    state = await peers[landlord].send('bid', version: state.version, bid: 3);
    expect(state.hand, hasLength(20));
    expect(state.bottom, hasLength(3));
    expect(state.bottom.every((id) => !allHands.contains(id)), isTrue);
    await expectLater(peers[landlord].send('pass', version: state.version),
        _error('must_lead'));
    final farmer = (landlord + 1) % 3;
    await expectLater(
        peers[landlord].send('play',
            version: state.version, cards: [dealt[farmer].hand.first]),
        _error('not_owned'));

    var moves = 0;
    while (state.phase == DoudizhuPhase.playing && moves < 60) {
      final actor = state.turn!;
      final mine = await peers[actor].send('state');
      state = state.trick.isEmpty
          ? await peers[actor]
              .send('play', version: mine.version, cards: [mine.hand.first])
          : await peers[actor].send('pass', version: mine.version);
      moves++;
    }
    expect(moves, 58);
    expect(state.phase, DoudizhuPhase.finished);
    expect(state.winner, landlord);
    expect(state.spring, 'spring');
    expect(state.scores![landlord], 12);
    final synced = await Future.wait([for (final p in peers) p.send('state')]);
    expect(
        synced.every((s) => s.winner == landlord && s.version == state.version),
        isTrue);
    final rematch = await host.peer.send('again', version: state.version);
    expect(rematch.phase, DoudizhuPhase.lobby);
    expect(rematch.hand, isEmpty);
    expect(rematch.players.map((p) => p!.ready), [true, false, false]);
    await second.leave();
    expect((await host.peer.send('state')).players[1], isNull);
  });
}
