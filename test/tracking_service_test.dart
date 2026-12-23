import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:elly_flutter/services/tracking_service.dart';

void main() {
  test('requests bounded flight data and parses positions', () async {
    final service = TrackingService(
      baseUrl: 'http://localhost:3001',
      client: MockClient((request) async {
        expect(request.url.path, '/api/tracking/flights');
        expect(request.url.queryParameters['west'], '68.000');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'abc',
                'name': 'TEST',
                'lat': 12,
                'lon': 77,
                'speedMps': 100,
              },
            ],
          }),
          200,
        );
      }),
    );
    final result = await service.fetch(
      const TrackingBounds(6, 68, 37.5, 98),
      ships: false,
    );
    expect(result.items.single.name, 'TEST');
    expect(result.items.single.speedMps, 100);
    expect(result.items.single.isShip, isFalse);
    service.close();
  });

  test('ship status and errors are surfaced', () async {
    final service = TrackingService(
      baseUrl: 'http://localhost:3001',
      client: MockClient(
        (request) async => request.url.path.endsWith('ships')
            ? http.Response('{"items":[],"status":"unconfigured"}', 200)
            : http.Response('Unavailable', 502),
      ),
    );
    const bounds = TrackingBounds(6, 68, 37.5, 98);
    expect((await service.fetch(bounds, ships: true)).status, 'unconfigured');
    await expectLater(service.fetch(bounds, ships: false), throwsException);
    service.close();
  });

  test('rejects invalid coordinates', () {
    expect(
      () => TrackedVehicle.fromJson({
        'id': 'bad',
        'lat': 91,
        'lon': 0,
      }, isShip: true),
      throwsFormatException,
    );
  });
}
