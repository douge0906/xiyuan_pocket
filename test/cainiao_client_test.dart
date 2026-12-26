import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:xiyuan_pocket/services/cainiao/cainiao_client.dart';

http.Client _mock(Map<String, dynamic> Function(Uri uri) handler) {
  return MockClient((req) async {
    final body = handler(req.url);
    return http.Response(jsonEncode(body), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
  });
}

Map<String, dynamic> _stationBody(List<dynamic> stations) => {
      'ret': ['SUCCESS::调用成功'],
      'data': {
        'data': {'stationPackageAssembleList': stations},
      },
    };

void main() {
  final jar = {'_m_h5_tk': 'abc123_1700000000000', 'cookie2': 'c2'};

  group('CainiaoClient 身份码', () {
    test('取 data.data.identityCode', () async {
      final c = CainiaoClient(jar,
          httpClient: _mock((_) => {
                'ret': ['SUCCESS::调用成功'],
                'data': {
                  'data': {'identityCode': 'ABC123'}
                }
              }));
      expect(await c.fetchIdentityCode(), 'ABC123');
    });

    test('空码抛 parse 异常', () async {
      final c = CainiaoClient(jar,
          httpClient: _mock((_) => {
                'ret': ['SUCCESS::调用成功'],
                'data': {'data': {}}
              }));
      expect(
        () => c.fetchIdentityCode(),
        throwsA(isA<CainiaoException>()
            .having((e) => e.kind, 'kind', CainiaoErrorKind.parse)),
      );
    });

    test('SESSION_EXPIRED 映射为需重新登录', () async {
      final c = CainiaoClient(jar,
          httpClient: _mock((_) => {
                'ret': ['FAIL_SYS_SESSION_EXPIRED::Session过期']
              }));
      expect(
        () => c.fetchIdentityCode(),
        throwsA(isA<CainiaoException>()
            .having((e) => e.needsLogin, 'needsLogin', true)),
      );
    });

    test('TOKEN_EXPIRED 自动重试一次', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        if (calls == 1) {
          return http.Response(
              jsonEncode({'ret': ['FAIL_SYS_TOKEN_EXOIRED::令牌过期']}), 200,
              headers: {
                'content-type': 'application/json',
                'set-cookie': '_m_h5_tk=newtoken_1700000001000; path=/'
              });
        }
        return http.Response(
            jsonEncode({
              'ret': ['SUCCESS::调用成功'],
              'data': {
                'data': {'identityCode': 'OK'}
              }
            }),
            200,
            headers: {'content-type': 'application/json'});
      });
      final c = CainiaoClient(Map.of(jar), httpClient: client);
      expect(await c.fetchIdentityCode(), 'OK');
      expect(calls, 2);
    });
  });

  group('CainiaoClient 列表解析', () {
    test('解析驿站与待取/已取包裹', () async {
      final body = _stationBody([
        {
          'stationMessageDTO': {
            'stationName': '菜鸟驿站(学校店)',
            'stationAddress': '1 号楼',
            'stationId': 'S1',
          },
          'groupList': [
            {
              'certainPickupWaybillList': [
                {
                  'waybillNo': 'YT123',
                  'pickupCode': '3-2-1001',
                  'status': '3',
                  'upCpCode': 'YTO',
                  'privacyNumber': '12345678',
                  'collectionTime': 1700000000000,
                },
                {
                  'waybillNo': 'YT456',
                  'pickupCode': '3-2-1002',
                  'status': '5',
                  'upCpCode': 'ZTO',
                  'signTime': 1700000100000,
                },
              ]
            }
          ],
        }
      ]);
      final c = CainiaoClient(jar, httpClient: _mock((_) => body));
      final stations = await c.fetchStations(pages: 1);
      expect(stations, hasLength(1));
      expect(stations.first.name, '菜鸟驿站(学校店)');
      expect(stations.first.address, '1 号楼');
      expect(stations.first.waiting, hasLength(1));
      expect(stations.first.picked, hasLength(1));
      final p = stations.first.waiting.first;
      expect(p.waybillNo, 'YT123');
      expect(p.pickupCode, '3-2-1001');
      expect(p.carrier, '圆通速递');
      expect(p.tailLabel, '5678');
      expect(p.arrivedAt!.millisecondsSinceEpoch, 1700000000000);
    });

    test('空列表直接结束', () async {
      final c = CainiaoClient(jar, httpClient: _mock((_) => _stationBody([])));
      expect(await c.fetchStations(pages: 2), isEmpty);
    });
  });

  group('CainiaoClient 脱敏码补全', () {
    test('列表已有完整码时直接返回，不再查单', () async {
      var packageCalls = 0;
      final client = MockClient((req) async {
        packageCalls++;
        return http.Response(
            jsonEncode(_stationBody([
              {
                'stationMessageDTO': {'stationId': 'S1'},
                'groupList': [
                  {
                    'certainPickupWaybillList': [
                      {'waybillNo': 'YT123', 'pickupCode': 'A-1-100', 'status': '3'}
                    ]
                  }
                ],
              }
            ])),
            200,
            headers: {'content-type': 'application/json'});
      });
      final c = CainiaoClient(jar, httpClient: client);
      expect(await c.resolvePickupCode('YT123'), 'A-1-100');
      expect(packageCalls, 1);
    });

    test('脱敏码经查单确认在站后回列表补全', () async {
      var listCalls = 0;
      var searchCalls = 0;
      final client = MockClient((req) async {
        final api = req.url.queryParameters['api'] ?? '';
        Map<String, dynamic> body;
        if (api == CainiaoClient.apiMultiOneSearch) {
          searchCalls++;
          body = {
            'ret': ['SUCCESS::调用成功'],
            'data': {
              'data': {
                'pkgResultResps': [
                  {
                    'certainPickupWaybillList': [
                      {'waybillNo': 'YT123', 'status': '3', 'pickupCode': '***'}
                    ]
                  }
                ]
              }
            }
          };
        } else {
          listCalls++;
          final complete = listCalls >= 4;
          body = _stationBody([
            {
              'stationMessageDTO': {'stationId': 'S1'},
              'groupList': [
                {
                  'certainPickupWaybillList': [
                    {
                      'waybillNo': 'YT123',
                      'pickupCode': complete ? 'A-1-100' : '3-***-1001',
                      'status': '3'
                    }
                  ]
                }
              ],
            }
          ]);
        }
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json'});
      });
      final c = CainiaoClient(jar, httpClient: client);
      expect(await c.resolvePickupCode('YT123'), 'A-1-100');
      expect(searchCalls, 1);
    });

    test('已取单不再补码', () async {
      final client = MockClient((req) async {
        final api = req.url.queryParameters['api'] ?? '';
        Map<String, dynamic> body;
        if (api == CainiaoClient.apiMultiOneSearch) {
          body = {
            'ret': ['SUCCESS::调用成功'],
            'data': {
              'data': {
                'pkgResultResps': [
                  {
                    'certainPickupWaybillList': [
                      {'waybillNo': 'YT123', 'status': '5', 'pickupCode': '***'}
                    ]
                  }
                ]
              }
            }
          };
        } else {
          body = _stationBody([
            {
              'stationMessageDTO': {'stationId': 'S1'},
              'groupList': [
                {
                  'certainPickupWaybillList': [
                    {
                      'waybillNo': 'YT123',
                      'pickupCode': '3-***-1001',
                      'status': '5'
                    }
                  ]
                }
              ],
            }
          ]);
        }
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json'});
      });
      final c = CainiaoClient(jar, httpClient: client);
      expect(await c.resolvePickupCode('YT123'), isNull);
    });

    test('补码时登录失效要抛出，不能当成查无此单', () async {
      final client = MockClient((req) async {
        final api = req.url.queryParameters['api'] ?? '';
        final body = api == CainiaoClient.apiMultiOneSearch
            ? {'ret': ['FAIL_SYS_SESSION_EXPIRED::Session过期']}
            : _stationBody([
                {
                  'stationMessageDTO': {'stationId': 'S1'},
                  'groupList': [
                    {
                      'certainPickupWaybillList': [
                        {'waybillNo': 'YT123', 'pickupCode': '3-***-1001', 'status': '3'}
                      ]
                    }
                  ],
                }
              ]);
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json'});
      });
      final c = CainiaoClient(jar, httpClient: client);
      await expectLater(
        c.resolvePickupCode('YT123'),
        throwsA(isA<CainiaoException>()
            .having((e) => e.kind, 'kind', CainiaoErrorKind.sessionExpired)),
      );
    });

    test('status 缺失或 signTime 为 0 不算已取', () async {
      final body = _stationBody([
        {
          'stationMessageDTO': {'stationId': 'S1'},
          'groupList': [
            {
              'certainPickupWaybillList': [
                {'waybillNo': 'YT001', 'pickupCode': '1-1-1', 'signTime': 0},
                {'waybillNo': 'YT002', 'pickupCode': '1-1-2'},
              ]
            }
          ],
        }
      ]);
      final c = CainiaoClient(jar, httpClient: _mock((_) => body));
      final stations = await c.fetchStations(pages: 1);
      expect(stations.first.waiting, hasLength(2));
      expect(stations.first.picked, isEmpty);
    });
  });
}
