import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/doudizhu_room.dart';
import 'package:xiyuan_pocket/services/doudizhu_lan.dart';

Matcher _error(String code) =>
    throwsA(isA<DoudizhuRoomError>().having((e) => e.code, 'code', code));

void main() {
  test('自动发现同网房间，三人走真实 HTTP 完成对局并原桌重开', () async {
    final host = await DoudizhuLanHost.create('甲',
        bindAddress: InternetAddress.loopbackIPv4);
    addTearDown(host.close);
    Future<List<DoudizhuLanRoom>> scan() =>
        DoudizhuLanRoom.discover(target: InternetAddress.loopbackIPv4);
    final listed = (await scan()).single;
    expect(listed.hostName, '甲');
    expect(listed.players, 1);
    final (second, secondState) = await listed.join('乙');
    addTearDown(second.close);
    final (third, thirdState) = await listed.join('丙');
    addTearDown(third.close);
    await expectLater(listed.join('丁'), _error('full'));
    expect(await scan(), isEmpty);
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
    expect((await scan()).single.players, 2);
  });
}
