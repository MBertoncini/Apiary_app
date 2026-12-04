import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiary_app/services/meteo_service.dart';

Map<String, dynamic> _risposta({
  Map<String, dynamic>? current,
  Map<String, dynamic>? daily,
}) =>
    {
      'current': current ??
          {
            'time': '2026-12-04T10:00',
            'temperature_2m': 7.4,
            'apparent_temperature': 5.1,
            'relative_humidity_2m': 81,
            'wind_speed_10m': 6.2,
            'precipitation': 0,
            'weather_code': 3,
            'surface_pressure': 1012.3,
            'is_day': 1,
          },
      'daily': daily ??
          {
            'time': ['2026-12-04', '2026-12-05', '2026-12-06'],
            'weather_code': [3, 61, 0],
            'temperature_2m_max': [9.1, 8.0, 10.2],
            'temperature_2m_min': [2.3, 4.1, 1.0],
            'precipitation_sum': [0.0, 6.4, 0.0],
          },
    };

/// Client finto che risponde in sequenza e conta le richieste.
class _Sequenza {
  _Sequenza(this.risposte);
  final List<Object> risposte; // http.Response o eccezione da lanciare
  int richieste = 0;

  http.Client get client => MockClient((req) async {
        final r = risposte[richieste < risposte.length
            ? richieste
            : risposte.length - 1];
        richieste++;
        if (r is http.Response) return r;
        throw r;
      });
}

http.Response _ok([Map<String, dynamic>? body]) =>
    http.Response(jsonEncode(body ?? _risposta()), 200);

void main() {
  setUp(MeteoService.clearCache);

  group('parseResponse', () {
    final t = DateTime(2026, 12, 4, 10);

    test('risposta completa', () {
      final d = MeteoService.parseResponse(jsonEncode(_risposta()),
          fetchedAt: t)!;
      expect(d.current.temperature, 7.4);
      expect(d.current.humidity, 81);
      expect(d.current.weatherCode, 3);
      expect(d.daily.length, 3);
      expect(d.daily[1].precipitationSum, 6.4);
      expect(d.stale, isFalse);
    });

    test('valori secondari null: la risposta resta valida', () {
      final d = MeteoService.parseResponse(
          jsonEncode(_risposta(current: {
            'time': '2026-12-04T10:00',
            'temperature_2m': 7.4,
            'weather_code': 3,
            'apparent_temperature': null,
            'surface_pressure': null,
          })),
          fetchedAt: t)!;
      expect(d.current.pressure, isNull);
      expect(d.current.apparentTemperature, isNull);
      expect(d.current.isDay, isTrue);
    });

    test('giorni di previsione con null saltati, gli altri restano', () {
      final d = MeteoService.parseResponse(
          jsonEncode(_risposta(daily: {
            'time': ['2026-12-04', '2026-12-05', '2026-12-06'],
            'weather_code': [3, null, 0],
            'temperature_2m_max': [9.1, 8.0, null],
            'temperature_2m_min': [2.3, 4.1, 1.0],
            'precipitation_sum': [null, 6.4],
          })),
          fetchedAt: t)!;
      expect(d.daily.length, 1);
      expect(d.daily.first.date, DateTime(2026, 12, 4));
      expect(d.daily.first.precipitationSum, 0.0);
    });

    test('senza temperatura attuale, JSON rotto o daily assente', () {
      expect(
          MeteoService.parseResponse(
              jsonEncode(_risposta(current: {
                'time': '2026-12-04T10:00',
                'temperature_2m': null,
                'weather_code': 3,
              })),
              fetchedAt: t),
          isNull);
      expect(MeteoService.parseResponse('<html>', fetchedAt: t), isNull);
      expect(MeteoService.parseResponse('[]', fetchedAt: t), isNull);
      final senzaDaily = MeteoService.parseResponse(
          jsonEncode({'current': _risposta()['current']}),
          fetchedAt: t);
      expect(senzaDaily!.daily, isEmpty);
    });
  });

  group('fetchMeteo: errori e tentativi', () {
    MeteoService servizio(_Sequenza s, {DateTime Function()? now}) =>
        MeteoService(client: s.client, retryDelay: Duration.zero, now: now);

    test('429: nessun secondo tentativo, null senza cache', () async {
      final s = _Sequenza([http.Response('troppe richieste', 429)]);
      expect(await servizio(s).fetchMeteo(45.1, 11.2), isNull);
      expect(s.richieste, 1);
    });

    test('500 poi ok: un solo tentativo in piu\'', () async {
      final s = _Sequenza([http.Response('errore', 500), _ok()]);
      final d = await servizio(s).fetchMeteo(45.1, 11.2);
      expect(d, isNotNull);
      expect(s.richieste, 2);
    });

    test('500 ripetuto: si ferma a 2 richieste', () async {
      final s = _Sequenza([http.Response('errore', 503)]);
      expect(await servizio(s).fetchMeteo(45.1, 11.2), isNull);
      expect(s.richieste, 2);
    });

    test('rete assente: 2 richieste e null', () async {
      final s = _Sequenza([const SocketException('nessuna rete')]);
      expect(await servizio(s).fetchMeteo(45.1, 11.2), isNull);
      expect(s.richieste, 2);
    });

    test('timeout: nessun secondo tentativo', () async {
      final s = _Sequenza([TimeoutException('lento')]);
      expect(await servizio(s).fetchMeteo(45.1, 11.2), isNull);
      expect(s.richieste, 1);
    });

    test('400: nessun secondo tentativo', () async {
      final s = _Sequenza([http.Response('{"reason":"x"}', 400)]);
      expect(await servizio(s).fetchMeteo(45.1, 11.2), isNull);
      expect(s.richieste, 1);
    });
  });

  group('fetchMeteo: cache', () {
    test('entro 15 minuti nessuna nuova richiesta', () async {
      var adesso = DateTime(2026, 12, 4, 10, 0);
      final s = _Sequenza([_ok()]);
      final m = MeteoService(
          client: s.client, retryDelay: Duration.zero, now: () => adesso);
      await m.fetchMeteo(45.1, 11.2);
      adesso = adesso.add(const Duration(minutes: 10));
      final d = await m.fetchMeteo(45.1, 11.2);
      expect(s.richieste, 1);
      expect(d!.stale, isFalse);
    });

    test('Open-Meteo giu\': ultimi dati in cache marcati stale', () async {
      var adesso = DateTime(2026, 12, 4, 10, 0);
      final s = _Sequenza([_ok(), http.Response('troppe richieste', 429)]);
      final m = MeteoService(
          client: s.client, retryDelay: Duration.zero, now: () => adesso);
      await m.fetchMeteo(45.1, 11.2);
      adesso = adesso.add(const Duration(hours: 2));
      final d = await m.fetchMeteo(45.1, 11.2);
      expect(s.richieste, 2);
      expect(d, isNotNull);
      expect(d!.stale, isTrue);
      expect(d.fetchedAt, DateTime(2026, 12, 4, 10, 0));
    });

    test('cache piu\' vecchia di 24 ore non usata', () async {
      var adesso = DateTime(2026, 12, 4, 10, 0);
      final s = _Sequenza([_ok(), http.Response('troppe richieste', 429)]);
      final m = MeteoService(
          client: s.client, retryDelay: Duration.zero, now: () => adesso);
      await m.fetchMeteo(45.1, 11.2);
      adesso = adesso.add(const Duration(hours: 25));
      expect(await m.fetchMeteo(45.1, 11.2), isNull);
    });

    test('coordinate diverse non condividono la cache', () async {
      final s = _Sequenza([_ok()]);
      final m = MeteoService(client: s.client, retryDelay: Duration.zero);
      await m.fetchMeteo(45.1, 11.2);
      await m.fetchMeteo(44.5, 11.3);
      expect(s.richieste, 2);
    });
  });
}
