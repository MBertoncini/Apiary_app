import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apiary_app/constants/api_constants.dart';
import 'package:apiary_app/l10n/strings_it.dart';
import 'package:apiary_app/models/meteo_giornaliero.dart';
import 'package:apiary_app/services/api_service.dart';
import 'package:apiary_app/services/auth_token_provider.dart';
import 'package:apiary_app/services/language_service.dart';
import 'package:apiary_app/services/meteo_storico_service.dart';
import 'package:apiary_app/widgets/meteo_storico_widget.dart';

class _NoAuth implements AuthTokenProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('auth non usata nei test');
}

class _TokenAuth implements AuthTokenProvider {
  @override
  Future<String?> getToken() async => 'token-di-prova';
  @override
  Future<bool> refreshToken() async => false;
  @override
  Future<void> onSessionExpired() async {}
}

/// ApiService finto: risponde ai GET con le pagine registrate per URL e
/// annota il timeout chiesto per ogni richiesta.
class _FakeApi extends ApiService {
  _FakeApi(this.pagine) : super(_NoAuth());

  final Map<String, dynamic> pagine;
  final List<String> richieste = [];
  final List<Duration?> timeouts = [];

  @override
  Future<dynamic> get(String endpoint, {Duration? timeout}) async {
    richieste.add(endpoint);
    timeouts.add(timeout);
    final r = pagine[endpoint];
    if (r == null) throw StateError('GET inatteso: $endpoint');
    if (r is Exception) throw r;
    return r;
  }
}

Map<String, dynamic> _riga(DateTime d, {double? tmin = 5, double? tmax = 15}) => {
      'id': d.day + d.month * 100,
      'apiario': 7,
      'data': '${d.year}-${d.month.toString().padLeft(2, '0')}'
          '-${d.day.toString().padLeft(2, '0')}',
      'temp_min': tmin,
      'temp_max': tmax,
      'temp_mean': (tmin != null && tmax != null) ? (tmin + tmax) / 2 : null,
      'precip_mm': '1.5',
      'gdd_base10': 0.5,
      'source': 'archive',
      'updated_at': null,
    };

List<Map<String, dynamic>> _righe(DateTime primo, int n) =>
    [for (var i = 0; i < n; i++) _riga(primo.add(Duration(days: i)))];

void main() {
  group('MeteoStoricoService.getMeteoGiornaliero', () {
    final start = DateTime(2026, 11, 4);
    final end = DateTime(2026, 12, 3);
    final url1 = '${ApiConstants.apiarioMeteoGiornalieroUrlOf(7)}'
        '?start=2026-11-04&end=2026-12-03';
    final url2 = '$url1&page=2';

    test('30 giorni su 2 pagine: arrivano anche gli ultimi 10', () async {
      final api = _FakeApi({
        url1: {'count': 30, 'next': url2, 'results': _righe(start, 20)},
        url2: {
          'count': 30,
          'next': null,
          'results': _righe(start.add(const Duration(days: 20)), 10),
        },
      });
      final rows = await MeteoStoricoService(api)
          .getMeteoGiornaliero(7, start: start, end: end);

      expect(rows.length, 30);
      expect(rows.first.data, DateTime(2026, 11, 4));
      expect(rows.last.data, DateTime(2026, 12, 3));
      expect(api.richieste.map((u) => u.contains('page=2')), [false, true]);
      expect(api.timeouts,
          everyElement(MeteoStoricoService.requestTimeout));
    });

    test('righe senza data scartate, doppioni e ordine sistemati', () async {
      final api = _FakeApi({
        url1: {
          'count': 4,
          'next': null,
          'results': [
            _riga(DateTime(2026, 11, 6)),
            {'id': 99, 'apiario': 7, 'data': null},
            _riga(DateTime(2026, 11, 5), tmin: null, tmax: null),
            _riga(DateTime(2026, 11, 6)),
          ],
        },
      });
      final rows = await MeteoStoricoService(api)
          .getMeteoGiornaliero(7, start: start, end: end);

      expect(rows.map((r) => r.data.day), [5, 6]);
      expect(rows.first.tempMin, isNull);
      expect(rows.first.precipMm, 1.5); // decimale come stringa
    });

    test('errore HTTP propagato, nessuna lista parziale', () async {
      final api = _FakeApi({
        url1: {'count': 30, 'next': url2, 'results': _righe(start, 20)},
        url2: HttpStatusException(statusCode: 500, body: 'errore'),
      });
      expect(
          MeteoStoricoService(api).getMeteoGiornaliero(7, start: start, end: end),
          throwsA(isA<HttpStatusException>()));
    });
  });

  group('MeteoStats', () {
    test('fromRows ignora i null come il server', () {
      final rows = [
        MeteoGiornaliero.fromJson(_riga(DateTime(2026, 11, 1), tmin: 2, tmax: 10)),
        MeteoGiornaliero.fromJson(_riga(DateTime(2026, 11, 2), tmin: null, tmax: null)),
        MeteoGiornaliero.fromJson(_riga(DateTime(2026, 11, 3), tmin: 4, tmax: 20)),
      ];
      final s = MeteoStats.fromRows(rows,
          start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 3));
      expect(s.giorni, 3);
      expect(s.tempMin, 2);
      expect(s.tempMax, 20);
      expect(s.tempMedia, 9); // media di 6 e 12, la riga null non conta
      expect(s.precipTotale, 4.5);
      expect(s.gddCumulato, 1.5);
      expect(s.umiditaMedia, isNull);
    });

    test('fromRows con lista vuota', () {
      final s = MeteoStats.fromRows(const [],
          start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 30));
      expect(s.giorni, 0);
      expect(s.tempMedia, isNull);
      expect(s.gddCumulato, isNull);
    });

    test('fromJson con aggregati null (periodo senza dati)', () {
      final s = MeteoStats.fromJson({
        'giorni': 0,
        'temp_min': null,
        'temp_media': null,
        'precip_totale': null,
        'gdd_cumulato': null,
        'start': '2026-11-04',
        'end': '2026-12-03',
      });
      expect(s.giorni, 0);
      expect(s.tempMedia, isNull);
    });
  });

  group('ApiService.get con timeout', () {
    test('il server non risponde: TimeoutException', () async {
      final client = MockClient((req) async {
        await Future.delayed(const Duration(milliseconds: 300));
        return http.Response('{}', 200);
      });
      await http.runWithClient(() async {
        final api = ApiService(_TokenAuth());
        await expectLater(
            api.get('/apiari/', timeout: const Duration(milliseconds: 50)),
            throwsA(isA<TimeoutException>()));
      }, () => client);
    });

    test('risposta in tempo: nessun effetto', () async {
      final client = MockClient(
          (req) async => http.Response(jsonEncode({'ok': true}), 200));
      await http.runWithClient(() async {
        final api = ApiService(_TokenAuth());
        final r = await api.get('/apiari/',
            timeout: const Duration(seconds: 5));
        expect(r, {'ok': true});
      }, () => client);
    });

    test('errore 500: HttpStatusException', () async {
      final client = MockClient((req) async => http.Response('boom', 500));
      await http.runWithClient(() async {
        final api = ApiService(_TokenAuth());
        await expectLater(
            api.get('/apiari/', timeout: const Duration(seconds: 5)),
            throwsA(isA<HttpStatusException>()
                .having((e) => e.statusCode, 'statusCode', 500)));
      }, () => client);
    });
  });

  group('MeteoStoricoWidget', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'language_code': 'it'});
    });

    Future<void> monta(WidgetTester tester, ApiService api) async {
      final lang = LanguageService();
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiService>.value(value: api),
          ChangeNotifierProvider<LanguageService>.value(value: lang),
        ],
        child: const MaterialApp(
          home: Scaffold(body: MeteoStoricoWidget(apiarioId: 7)),
        ),
      ));
    }

    testWidgets('risposta vecchia piu\' lenta non sovrascrive il periodo scelto',
        (tester) async {
      final api = _ApiACompleter();
      await monta(tester, api);
      await tester.pump();
      expect(api.attese.length, 1); // 90 giorni, ancora in corso

      await tester.tap(find.text(StringsIt().meteoStoricoRange30));
      await tester.pump();
      expect(api.attese.length, 2);

      final oggi = DateTime.now();
      final primo = DateTime(oggi.year, oggi.month, oggi.day)
          .subtract(const Duration(days: 30));
      // Arriva prima la risposta a 30 giorni, poi quella superata a 90.
      api.attese[1].complete(_righe(primo, 30));
      await tester.pumpAndSettle();
      api.attese[0].complete(_righe(primo.subtract(const Duration(days: 60)), 90));
      await tester.pumpAndSettle();

      expect(find.text('30'), findsOneWidget); // giorni nel riquadro KPI
      expect(find.text('90'), findsNothing);
    });

    testWidgets('timeout: messaggio di rete e Riprova, niente rotella infinita',
        (tester) async {
      final api = _ApiACompleter();
      await monta(tester, api);
      await tester.pump();
      api.attese[0].completeError(TimeoutException('lento'));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(StringsIt().meteoStoricoErrorRete), findsOneWidget);
      expect(find.text(StringsIt().btnRetry), findsOneWidget);
    });

    testWidgets('dati fermi a giorni fa: avviso con l\'ultima data',
        (tester) async {
      final api = _ApiACompleter();
      await monta(tester, api);
      await tester.pump();
      final oggi = DateTime.now();
      final primo = DateTime(oggi.year, oggi.month, oggi.day)
          .subtract(const Duration(days: 90));
      api.attese[0].complete(_righe(primo, 80)); // mancano gli ultimi 10
      await tester.pumpAndSettle();

      final ultimo = primo.add(const Duration(days: 79));
      final atteso = StringsIt().meteoStoricoDatiFinoAl(
          '${ultimo.day.toString().padLeft(2, '0')}/'
          '${ultimo.month.toString().padLeft(2, '0')}/${ultimo.year}');
      expect(find.text(atteso), findsOneWidget);
    });
  });
}

/// ApiService finto per il widget: ogni lista richiesta resta in attesa
/// finche' il test non completa il suo Completer.
class _ApiACompleter extends ApiService {
  _ApiACompleter() : super(_NoAuth());

  final List<Completer<List<dynamic>>> attese = [];

  @override
  Future<List<dynamic>> getAll(String endpoint, {Duration? timeout}) {
    final c = Completer<List<dynamic>>();
    attese.add(c);
    return c.future;
  }
}
