import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_client.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_models.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_signer.dart';

void main() {
  group('CainiaoSigner', () {
    test('token 取 _m_h5_tk 下划线前的部分', () {
      expect(CainiaoSigner.tokenOf('abc123_1690000000000'), 'abc123');
      expect(CainiaoSigner.tokenOf('abc123'), 'abc123');
      expect(CainiaoSigner.tokenOf(null), '');
      expect(CainiaoSigner.tokenOf(''), '');
    });

    test('签名是 md5(token&t&appKey&data) 的小写 32 位 hex', () {
      final sig = CainiaoSigner.sign(
        token: 'abc123',
        t: 1690000000000,
        data: '{"pageNo":1}',
      );
      expect(sig, hasLength(32));
      expect(sig, equals(sig.toLowerCase()));
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(sig), isTrue);
      // 固定向量（md5("&0&12574478&{}") / md5("abc123&1690000000000&12574478&{\"pageNo\":1}")）
      expect(
        CainiaoSigner.sign(token: '', t: 0, data: '{}'),
        'a5b9a56254820f4c3835b81aac5dc498',
      );
      expect(sig, '739ac84d6c2ff776e7a9ad181f202af3');
    });
  });

  group('CainiaoParcel', () {
    final base = CainiaoParcel(
      waybillNo: 'YT1234567890',
      stationName: '西苑菜鸟驿站',
      stationId: 'ST001',
      pickupCode: '22-5-7603',
      carrier: '中通快递',
      receiverTail: '13912349463',
      status: '3',
      picked: false,
      arrivedAt: DateTime(2026, 12, 25, 14, 32),
    );

    test('手机尾号取后四位', () {
      expect(base.tailLabel, '9463');
    });

    test('有取件码', () {
      expect(base.hasPickupCode, isTrue);
      expect(
        const CainiaoParcel(
          waybillNo: 'W',
          stationName: 'S',
          stationId: 'I',
          pickupCode: '',
          carrier: '',
          receiverTail: '',
          status: '3',
          picked: false,
        ).hasPickupCode,
        isFalse,
      );
    });

    test('到站时间文案：今天 / 昨天 / 月-日', () {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 9, 5);
      final p1 = _copy(base, arrivedAt: today);
      expect(p1.arrivedLabel, '今天 09:05');
      final p2 = _copy(base, arrivedAt: today.subtract(const Duration(days: 1)));
      expect(p2.arrivedLabel, '昨天 09:05');
      final p3 = _copy(base, arrivedAt: today.subtract(const Duration(days: 3)));
      expect(p3.arrivedLabel, endsWith('09:05'));
      expect(p3.arrivedLabel, contains('-'));
    });

    test('toJson / fromJson 往返', () {
      final back = CainiaoParcel.fromJson(base.toJson());
      expect(back.waybillNo, base.waybillNo);
      expect(back.pickupCode, base.pickupCode);
      expect(back.picked, base.picked);
      expect(back.arrivedAt, base.arrivedAt);
      expect(back.arrivedAt!.millisecondsSinceEpoch,
          base.arrivedAt!.millisecondsSinceEpoch);
    });
  });

  group('CainiaoStation', () {
    test('按是否已取分两组', () {
      final station = CainiaoStation(
        name: '西苑菜鸟驿站',
        address: '西苑',
        parcels: [
          _parcel('A', picked: false),
          _parcel('B', picked: true),
          _parcel('C', picked: false),
        ],
      );
      expect(station.waiting.map((e) => e.waybillNo), ['A', 'C']);
      expect(station.picked.map((e) => e.waybillNo), ['B']);
    });
  });

  group('CainiaoIdentity', () {
    test('新鲜时未过期，超过 ttl 过期', () {
      final fresh = CainiaoIdentity(
        code: 'XNST 8842 1907 3355',
        fetchedAt: DateTime.now(),
      );
      expect(fresh.expired, isFalse);
      expect(fresh.remaining.inSeconds, greaterThan(0));

      final old = CainiaoIdentity(
        code: 'X',
        fetchedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      expect(old.expired, isTrue);
      expect(old.remaining, Duration.zero);
    });
  });

  group('CainiaoException', () {
    test('sessionExpired 需要重新登录，其它类型不需要', () {
      const expired = CainiaoException(
          CainiaoErrorKind.sessionExpired, '登录过期');
      expect(expired.needsLogin, isTrue);
      const network = CainiaoException(CainiaoErrorKind.network, '网络');
      expect(network.needsLogin, isFalse);
      expect(expired.toString(), contains('sessionExpired'));
    });
  });
}

CainiaoParcel _parcel(String no, {bool picked = false}) {
  return CainiaoParcel(
    waybillNo: no,
    stationName: '西苑菜鸟驿站',
    stationId: 'ST001',
    pickupCode: picked ? '' : '1-1-0001',
    carrier: '中通快递',
    receiverTail: '9463',
    status: picked ? '2' : '3',
    picked: picked,
  );
}

CainiaoParcel _copy(CainiaoParcel p, {DateTime? arrivedAt}) {
  return CainiaoParcel(
    waybillNo: p.waybillNo,
    stationName: p.stationName,
    stationId: p.stationId,
    pickupCode: p.pickupCode,
    carrier: p.carrier,
    receiverTail: p.receiverTail,
    status: p.status,
    picked: p.picked,
    arrivedAt: arrivedAt ?? p.arrivedAt,
    signTime: p.signTime,
    imageUrl: p.imageUrl,
  );
}
