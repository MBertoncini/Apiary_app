import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:apiary_app/constants/api_constants.dart';
import 'package:apiary_app/database/dao/controllo_arnia_dao.dart';
import 'package:apiary_app/database/database_helper.dart';
import 'package:apiary_app/services/api_service.dart';
import 'package:apiary_app/services/auth_token_provider.dart';
import 'package:apiary_app/services/controllo_service.dart';

/// Il database locale finisce in una cartella temporanea, non nei documenti.
class _TempPathProvider extends PathProviderPlatform {
  _TempPathProvider(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _NoAuth implements AuthTokenProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('auth non usata nei test');
}

/// Una richiesta ricevuta dal server finto.
class _Richiesta {
  _Richiesta(this.metodo, this.url, [this.corpo]);
  final String metodo;
  final String url;
  final Map<String, dynamic>? corpo;

  @override
  String toString() => '$metodo $url';
}

/// Server finto: registra le richieste e risponde con [risposta], che puo'
/// restituire un valore, un Future o lanciare un'eccezione.
class _FakeApi extends ApiService {
  _FakeApi(this.risposta) : super(_NoAuth());

  FutureOr<dynamic> Function(_Richiesta r) risposta;
  final List<_Richiesta> richieste = [];

  Future<dynamic> _gestisci(_Richiesta r) async {
    richieste.add(r);
    return await risposta(r);
  }

  @override
  Future<dynamic> get(String endpoint, {Duration? timeout}) =>
      _gestisci(_Richiesta('GET', endpoint));

  @override
  Future<dynamic> post(String endpoint, Map<String, dynamic> data) =>
      _gestisci(_Richiesta('POST', endpoint, data));

  @override
  Future<dynamic> put(String endpoint, Map<String, dynamic> data) =>
      _gestisci(_Richiesta('PUT', endpoint, data));

  @override
  Future<dynamic> delete(String endpoint) =>
      _gestisci(_Richiesta('DELETE', endpoint));
}

/// Controllo come lo restituisce ControlloArniaDetailSerializer.
Map<String, dynamic> _server(int id,
        {int arnia = 10,
        String data = '2026-12-10',
        Object? peso,
        Object? differenza,
        int scorte = 3,
        String note = ''}) =>
    {
      'id': id,
      'colonia': 100 + arnia,
      'colonia_id': 100 + arnia,
      'arnia': arnia,
      'arnia_numero': arnia,
      'apiario_nome': 'Prova',
      'apiario_id': 7,
      'data': data,
      'utente': 3,
      'utente_username': 'prova',
      'telaini_scorte': scorte,
      'telaini_covata': 4,
      'presenza_regina': true,
      'sciamatura': false,
      'data_sciamatura': null,
      'note_sciamatura': null,
      'problemi_sanitari': false,
      'note_problemi': null,
      'note': note,
      'data_creazione': '${data}T10:00:00Z',
      'regina_vista': true,
      'uova_fresche': true,
      'celle_reali': false,
      'numero_celle_reali': 0,
      'regina_sostituita': false,
      'sostituzione_scatola': false,
      'telaini_config': '["covata","scorte"]',
      'peso_kg': peso,
      'peso_differenza_kg': differenza,
    };

/// Dati come li invia il form del controllo (controllo_form_screen.dart).
/// I bool vanno passati come 0/1 alla cache: sqflite su Android li converte,
/// l'FFI dei test no.
Map<String, dynamic> _form(
        {int arnia = 10,
        String data = '2026-12-12',
        double? peso,
        int scorte = 5,
        String note = 'offline'}) =>
    {
      'arnia': arnia,
      'colonia': 100 + arnia,
      'data': data,
      'telaini_scorte': scorte,
      'telaini_covata': 2,
      'presenza_regina': 1,
      'regina_vista': 0,
      'uova_fresche': 1,
      'celle_reali': 0,
      'numero_celle_reali': 0,
      'regina_sostituita': 0,
      'sciamatura': 0,
      'problemi_sanitari': 0,
      'note': note,
      'telaini_config': '["covata","covata"]',
      'peso_kg': peso,
    };

/// Il server crea il controllo con [id] a partire dal corpo ricevuto.
Map<String, dynamic> _creato(int id, Map<String, dynamic> corpo) => {
      ..._server(id,
          arnia: corpo['arnia'] as int,
          data: corpo['data'] as String,
          scorte: corpo['telaini_scorte'] as int,
          note: corpo['note'] as String,
          peso: corpo['peso_kg']?.toString()),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  final dao = ControlloArniaDao();
  final db = DatabaseHelper();

  Future<bool> offline() async => false;
  Future<bool> online() async => true;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('apiary_offline_test_');
    PathProviderPlatform.instance = _TempPathProvider(tempDir.path);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDownAll(() async {
    await (await db.database).close();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {
      // Su Windows il file puo' restare bloccato per poco: non e' un errore.
    }
  });

  setUp(() async {
    await (await db.database).delete(db.tableControlli);
  });

  Future<List<int>> idsInCache() async {
    final rows = await (await db.database)
        .query(db.tableControlli, columns: ['id'], orderBy: 'id');
    return rows.map((r) => r['id'] as int).toList();
  }

  group('controllo creato offline', () {
    test('id locale negativo, POST una volta sola, id sostituito', () async {
      final api = _FakeApi((r) => _creato(501, r.corpo!));

      final salvato = await ControlloService(api, isOnline: offline)
          .saveControllo(_form(peso: 31.5));
      expect(salvato['id'], isNegative);
      expect(await idsInCache(), [salvato['id']]);
      expect(salvato['sync_status'], 'pending');
      expect(api.richieste, isEmpty);

      final servizio = ControlloService(api, isOnline: online);
      expect(await servizio.syncPendingControlli(), 1);

      expect(api.richieste.map((r) => '$r'),
          ['POST ${ApiConstants.controlliUrl}']);
      final corpo = api.richieste.single.corpo!;
      // Solo i campi del form, con i bool veri e la colonia del modello API.
      expect(corpo, isNot(contains('id')));
      expect(corpo, isNot(contains('sync_status')));
      expect(corpo, isNot(contains('last_updated')));
      expect(corpo, isNot(contains('utente')));
      expect(corpo, isNot(contains('peso_differenza_kg')));
      expect(corpo['colonia'], 110);
      expect(corpo['arnia'], 10);
      expect(corpo['presenza_regina'], isTrue);
      expect(corpo['regina_vista'], isFalse);
      expect(corpo['telaini_scorte'], 5);
      expect(corpo['note'], 'offline');
      expect(corpo['peso_kg'], 31.5);

      // La riga locale ora e' quella del server.
      expect(await idsInCache(), [501]);
      final riga = (await dao.getById(501))!;
      expect(riga['sync_status'], 'synced');
      expect(riga['utente'], 3);
      expect(riga['note'], 'offline');

      // Una seconda sync non reinvia nulla.
      expect(await servizio.syncPendingControlli(), 0);
      expect(api.richieste, hasLength(1));
    });

    test('due controlli offline hanno id diversi e partono entrambi',
        () async {
      var prossimo = 600;
      final api = _FakeApi((r) => _creato(prossimo++, r.corpo!));
      final offlineSrv = ControlloService(api, isOnline: offline);

      final a = await offlineSrv.saveControllo(_form(note: 'a'));
      final b = await offlineSrv.saveControllo(_form(note: 'b'));
      expect(a['id'], isNegative);
      expect(b['id'], isNegative);
      expect(a['id'], isNot(b['id']));

      expect(await ControlloService(api, isOnline: online)
          .syncPendingControlli(), 2);
      expect(api.richieste.where((r) => r.metodo == 'POST'), hasLength(2));
      expect(await idsInCache(), [600, 601]);
    });

    test('ordine di invio: modifiche, poi i nuovi nell\'ordine di creazione',
        () async {
      // Controllo del server modificato offline.
      await dao.syncFromServer([_server(70, note: 'server')]);
      await dao.update(70, {'note': 'modifica'});
      // Controllo offline di una versione vecchia, migrato a id negativo.
      await dao.insert({..._server(-14, note: 'migrato'), 'utente': 0}
          .map((k, v) => MapEntry(k, v is bool ? (v ? 1 : 0) : v)));
      final offlineSrv =
          ControlloService(_FakeApi((r) => fail('offline')), isOnline: offline);
      await offlineSrv.saveControllo(_form(note: 'primo'));
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await offlineSrv.saveControllo(_form(note: 'secondo'));

      var prossimo = 610;
      final api = _FakeApi((r) => r.metodo == 'PUT'
          ? _server(70, note: r.corpo!['note'] as String)
          : _creato(prossimo++, r.corpo!));
      expect(await ControlloService(api, isOnline: online)
          .syncPendingControlli(), 4);

      expect(api.richieste.map((r) => '${r.metodo} ${r.corpo!['note']}'), [
        'PUT modifica',
        'POST migrato',
        'POST primo',
        'POST secondo',
      ]);
    });

    test('errore del server: la riga resta pendente e riparte dopo', () async {
      final api = _FakeApi(
          (r) => throw HttpStatusException(statusCode: 500, body: 'errore'));
      final id = (await ControlloService(api, isOnline: offline)
          .saveControllo(_form()))['id'] as int;

      final servizio = ControlloService(api, isOnline: online);
      expect(await servizio.syncPendingControlli(), 0);
      expect(await idsInCache(), [id]);
      expect((await dao.getById(id))!['sync_status'], 'pending');

      // Rete caduta: idem.
      api.risposta = (r) => throw const SocketException('rete assente');
      expect(await servizio.syncPendingControlli(), 0);
      expect((await dao.getById(id))!['sync_status'], 'pending');

      // Il server torna: il controllo parte.
      api.risposta = (r) => _creato(502, r.corpo!);
      expect(await servizio.syncPendingControlli(), 1);
      expect(await idsInCache(), [502]);
      expect(api.richieste.where((r) => r.metodo == 'POST'), hasLength(3));
    });

    test('sync in contemporanea: un solo invio', () async {
      final rilascia = Completer<void>();
      final api = _FakeApi((r) async {
        await rilascia.future;
        return _creato(503, r.corpo!);
      });
      await ControlloService(api, isOnline: offline).saveControllo(_form());

      final prima = ControlloService(api, isOnline: online)
          .syncPendingControlli();
      final seconda = ControlloService(api, isOnline: online)
          .syncPendingControlli();
      rilascia.complete();
      await Future.wait([prima, seconda]);

      expect(api.richieste.where((r) => r.metodo == 'POST'), hasLength(1));
      expect(await idsInCache(), [503]);
    });

    test('modificato mentre la POST era in volo: la modifica non si perde',
        () async {
      final rilascia = Completer<void>();
      final api = _FakeApi((r) async {
        await rilascia.future;
        return _creato(504, r.corpo!);
      });
      final id = (await ControlloService(api, isOnline: offline)
          .saveControllo(_form(note: 'prima')))['id'] as int;

      final sync = ControlloService(api, isOnline: online)
          .syncPendingControlli();
      // Attende che la POST sia partita, poi modifica la riga.
      while (api.richieste.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await dao.update(id, {'note': 'dopo'});
      rilascia.complete();
      await sync;

      // La riga ha l'id del server ma resta in attesa con la nota nuova...
      expect(await idsInCache(), [504]);
      final riga = (await dao.getById(504))!;
      expect(riga['note'], 'dopo');
      expect(riga['sync_status'], 'pending');

      // ...e la sync successiva la invia con PUT, non con un'altra POST.
      api.risposta = (r) => _server(504, data: '2026-12-12', note: 'dopo');
      expect(await ControlloService(api, isOnline: online)
          .syncPendingControlli(), 1);
      expect(api.richieste.last.metodo, 'PUT');
      expect(api.richieste.last.url, '${ApiConstants.controlliUrl}504/');
      expect(api.richieste.last.corpo!['note'], 'dopo');
      expect((await dao.getById(504))!['sync_status'], 'synced');
    });

    test('modificato di nuovo offline: resta locale, nessuna PUT su id '
        'negativo', () async {
      final api = _FakeApi((r) => _creato(505, r.corpo!));
      final id = (await ControlloService(api, isOnline: offline)
          .saveControllo(_form(note: 'prima')))['id'] as int;

      await ControlloService(api, isOnline: offline)
          .updateControllo(id, _form(note: 'corretta'));
      expect(api.richieste, isEmpty);
      expect((await dao.getById(id))!['note'], 'corretta');

      expect(await ControlloService(api, isOnline: online)
          .syncPendingControlli(), 1);
      expect(api.richieste.single.metodo, 'POST');
      expect(api.richieste.single.corpo!['note'], 'corretta');
    });

    test('modifica online di un controllo locale: POST, non PUT', () async {
      final api = _FakeApi((r) => _creato(506, r.corpo!));
      final id = (await ControlloService(api, isOnline: offline)
          .saveControllo(_form()))['id'] as int;

      await ControlloService(api, isOnline: online)
          .updateControllo(id, _form(note: 'online'));

      expect(api.richieste.map((r) => r.metodo), ['POST']);
      expect(await idsInCache(), [506]);
      expect((await dao.getById(506))!['note'], 'online');
    });

    test('form aperto prima della sync: la modifica va sull\'id del server',
        () async {
      final api = _FakeApi((r) => _creato(507, r.corpo!));
      final id = (await ControlloService(api, isOnline: offline)
          .saveControllo(_form()))['id'] as int;
      await ControlloService(api, isOnline: online).syncPendingControlli();

      // Il form era stato aperto con l'id locale.
      api.risposta = (r) => _server(507, data: '2026-12-12', note: 'tardi');
      await ControlloService(api, isOnline: online)
          .updateControllo(id, _form(note: 'tardi'));

      expect(api.richieste.last.metodo, 'PUT');
      expect(api.richieste.last.url, '${ApiConstants.controlliUrl}507/');
      expect(await idsInCache(), [507]);
    });

    test('eliminato prima della sync: solo dalla cache, nessuna chiamata',
        () async {
      final api = _FakeApi((r) => fail('nessuna richiesta attesa: $r'));
      final id = (await ControlloService(api, isOnline: offline)
          .saveControllo(_form()))['id'] as int;

      await ControlloService(api, isOnline: online).deleteControllo(id);

      expect(await idsInCache(), isEmpty);
      expect(api.richieste, isEmpty);
    });
  });

  group('controllo del server modificato offline', () {
    test('PUT sull\'id giusto, una volta sola', () async {
      await dao.syncFromServer([_server(7, note: 'server'), _server(8)]);
      final api = _FakeApi((r) => _server(7, note: 'modificata', peso: '33.00'));

      await ControlloService(api, isOnline: offline)
          .updateControllo(7, _form(data: '2026-12-10', note: 'modificata', peso: 33));
      expect((await dao.getById(7))!['sync_status'], 'pending');
      expect(api.richieste, isEmpty);

      final servizio = ControlloService(api, isOnline: online);
      expect(await servizio.syncPendingControlli(), 1);
      expect(api.richieste.map((r) => '$r'),
          ['PUT ${ApiConstants.controlliUrl}7/']);
      expect(api.richieste.single.corpo!['note'], 'modificata');
      expect(api.richieste.single.corpo!['peso_kg'], 33.0);

      final riga = (await dao.getById(7))!;
      expect(riga['sync_status'], 'synced');
      expect(riga['note'], 'modificata');

      expect(await servizio.syncPendingControlli(), 0);
      expect(api.richieste, hasLength(1));
    });

    test('errore del server: la modifica resta in cache e pendente', () async {
      await dao.syncFromServer([_server(9, note: 'server')]);
      await dao.update(9, {'note': 'offline'});
      final api = _FakeApi(
          (r) => throw HttpStatusException(statusCode: 503, body: 'giu'));

      expect(await ControlloService(api, isOnline: online)
          .syncPendingControlli(), 0);

      final riga = (await dao.getById(9))!;
      expect(riga['note'], 'offline');
      expect(riga['sync_status'], 'pending');
    });

    test('il peso cambiato offline toglie la differenza del successivo',
        () async {
      await dao.syncFromServer([
        _server(20, data: '2026-12-01', peso: '30.00'),
        _server(21, data: '2026-12-05'), // senza peso: non conta
        _server(22, data: '2026-12-08', peso: '31.00', differenza: '1.00'),
        _server(23, data: '2026-12-12', peso: '32.00', differenza: '1.00'),
        _server(24, arnia: 11, data: '2026-12-09', peso: '20.00', differenza: '2.00'),
      ]);

      // Cambiano solo le note: le differenze restano.
      await dao.update(20, {'note': 'solo note', 'peso_kg': 30.0, 'data': '2026-12-01'});
      expect((await dao.getById(22))!['peso_differenza_kg'], 1.0);

      await dao.update(20, {'peso_kg': 29.0, 'data': '2026-12-01'});
      expect((await dao.getById(22))!['peso_differenza_kg'], isNull);
      // Il successivo ancora dopo e l'altra arnia non cambiano.
      expect((await dao.getById(23))!['peso_differenza_kg'], 1.0);
      expect((await dao.getById(24))!['peso_differenza_kg'], 2.0);
      // Le righe toccate solo per la differenza non diventano pendenti.
      expect((await dao.getById(22))!['sync_status'], 'synced');
    });

    test('un controllo offline con peso toglie la differenza del successivo',
        () async {
      await dao.syncFromServer([
        _server(30, data: '2026-12-01', peso: '30.00'),
        _server(31, data: '2026-12-10', peso: '32.00', differenza: '2.00'),
      ]);

      await ControlloService(_FakeApi((r) => fail('offline')), isOnline: offline)
          .saveControllo(_form(data: '2026-12-05', peso: 31));

      expect((await dao.getById(31))!['peso_differenza_kg'], isNull);
      expect((await dao.getById(31))!['sync_status'], 'synced');
    });
  });

  group('aggiornamento della cache dal server', () {
    test('non sovrascrive le righe in attesa di sync', () async {
      await dao.syncFromServer([_server(40, note: 'server')]);
      await dao.update(40, {'note': 'offline'});
      final nuovo = (await ControlloService(
              _FakeApi((r) => fail('offline')),
              isOnline: offline)
          .saveControllo(_form(note: 'nuovo')))['id'] as int;

      await dao.syncFromServer([_server(40, note: 'server di nuovo'), _server(41)]);
      await dao.replaceArnieFromServer([10], [_server(40, note: 'ancora'), _server(41)]);

      expect(await idsInCache(), [nuovo, 40, 41]);
      expect((await dao.getById(40))!['note'], 'offline');
      expect((await dao.getById(40))!['sync_status'], 'pending');
    });

    test('elenco dell\'arnia: prima la sync, poi il refresh', () async {
      const url = '${ApiConstants.arnieUrl}10/controlli/?days=90';
      await dao.syncFromServer([_server(50, note: 'server')]);
      await dao.update(50, {'note': 'offline'});
      await ControlloService(_FakeApi((r) => fail('offline')), isOnline: offline)
          .saveControllo(_form(note: 'nuovo'));

      final sulServer = <int, Map<String, dynamic>>{50: _server(50, note: 'server')};
      final api = _FakeApi((r) {
        if (r.metodo == 'POST') {
          return sulServer[508] = _creato(508, r.corpo!);
        }
        if (r.metodo == 'PUT') {
          return sulServer[50] = _server(50, note: r.corpo!['note'] as String);
        }
        if (r.url == url) return sulServer.values.toList();
        throw StateError('inatteso: $r');
      });

      final elenco = await ControlloService(api, isOnline: online)
          .getControlliByArnia(10);

      // Le modifiche offline partono prima del GET, quindi la risposta le
      // contiene gia'.
      expect(api.richieste.map((r) => r.metodo).last, 'GET');
      expect(api.richieste.map((r) => r.metodo).toSet(), {'POST', 'PUT', 'GET'});
      expect(elenco.map((c) => c['id']).toSet(), {50, 508});
      expect(elenco.firstWhere((c) => c['id'] == 50)['note'], 'offline');
      expect(elenco.every((c) => c['sync_status'] == 'synced'), isTrue);
    });

    test('elenco dell\'arnia con sync fallita: la modifica offline resta',
        () async {
      const url = '${ApiConstants.arnieUrl}10/controlli/?days=90';
      await dao.syncFromServer([_server(60, note: 'server')]);
      await dao.update(60, {'note': 'offline'});

      final api = _FakeApi((r) {
        if (r.metodo == 'PUT') {
          throw HttpStatusException(statusCode: 500, body: 'errore');
        }
        if (r.url == url) return [_server(60, note: 'server')];
        throw StateError('inatteso: $r');
      });

      final elenco = await ControlloService(api, isOnline: online)
          .getControlliByArnia(10);

      expect(elenco.single['note'], 'offline');
      expect(elenco.single['sync_status'], 'pending');
    });
  });

  test('payloadPerServer: niente campi locali, null omessi tranne il peso',
      () {
    final p = ControlloService.payloadPerServer({
      'id': -4,
      'colonia_id': 110,
      'arnia': 10,
      'data': '2026-12-12',
      'note': null,
      'note_sciamatura': null,
      'peso_kg': null,
      'sync_status': 'pending',
      'last_updated': 1,
      'utente': 0,
      'utente_username': '',
      'apiario_nome': '',
      'peso_differenza_kg': 1.0,
    });
    expect(p, {
      'arnia': 10,
      'data': '2026-12-12',
      'colonia': 110,
      'peso_kg': null,
    });
  });
}
