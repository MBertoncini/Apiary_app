import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:apiary_app/database/dao/controllo_arnia_dao.dart';
import 'package:apiary_app/database/database_helper.dart';
import 'package:apiary_app/utils/peso_arnia.dart';

/// Il database locale finisce in una cartella temporanea, non nei documenti.
class _TempPathProvider extends PathProviderPlatform {
  _TempPathProvider(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

/// Controllo come lo restituisce ControlloArniaDetailSerializer dopo la PR
/// server #7: peso_kg e' una stringa decimale o null.
Map<String, dynamic> _dettaglio(int id, {Object? peso, Object? differenza}) => {
      'id': id,
      'colonia': 110,
      'colonia_id': 110,
      'arnia': 10,
      'arnia_numero': 10,
      'apiario_nome': 'Prova',
      'apiario_id': 7,
      'data': '2026-11-20',
      'utente': 1,
      'utente_username': 'prova',
      'telaini_scorte': 3,
      'telaini_covata': 4,
      'presenza_regina': 1,
      'sciamatura': 0,
      'problemi_sanitari': 0,
      'note': '',
      'data_creazione': '2026-11-20T10:00:00Z',
      'regina_vista': 1,
      'uova_fresche': 1,
      'celle_reali': 0,
      'numero_celle_reali': 0,
      'regina_sostituita': 0,
      'telaini_config': null,
      'peso_kg': peso,
      'peso_differenza_kg': differenza,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  final dao = ControlloArniaDao();
  final db = DatabaseHelper();

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('apiary_peso_test_');
    PathProviderPlatform.instance = _TempPathProvider(tempDir.path);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    // Database di un'installazione esistente (schema 7, senza peso_kg) con
    // un controllo gia' in cache: l'apertura deve aggiungere la colonna.
    final vecchio = await databaseFactoryFfi.openDatabase(
      '${tempDir.path}${Platform.pathSeparator}apiario_manager.db',
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: (d, _) async {
          await d.execute('''
            CREATE TABLE controlli (
              id INTEGER PRIMARY KEY, colonia_id INTEGER, arnia INTEGER,
              arnia_numero INTEGER, apiario_nome TEXT NOT NULL,
              apiario_id INTEGER NOT NULL, data TEXT NOT NULL,
              utente INTEGER NOT NULL, utente_username TEXT NOT NULL,
              telaini_scorte INTEGER NOT NULL, telaini_covata INTEGER NOT NULL,
              presenza_regina INTEGER NOT NULL, sciamatura INTEGER NOT NULL,
              data_sciamatura TEXT, note_sciamatura TEXT,
              problemi_sanitari INTEGER NOT NULL, note_problemi TEXT, note TEXT,
              data_creazione TEXT NOT NULL, regina_vista INTEGER NOT NULL,
              uova_fresche INTEGER NOT NULL, celle_reali INTEGER NOT NULL,
              numero_celle_reali INTEGER NOT NULL,
              regina_sostituita INTEGER NOT NULL, telaini_config TEXT,
              sync_status TEXT NOT NULL, last_updated INTEGER NOT NULL
            )
          ''');
          final riga = Map<String, dynamic>.from(_dettaglio(1))
            ..remove('colonia')
            ..remove('peso_kg')
            ..remove('peso_differenza_kg');
          await d.insert('controlli',
              {...riga, 'sync_status': 'synced', 'last_updated': 0});
        },
      ),
    );
    await vecchio.close();
  });

  tearDownAll(() async {
    await (await db.database).close();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {
      // Su Windows il file puo' restare bloccato per poco: non e' un errore.
    }
  });

  test(
      'aggiornamento dallo schema 7: colonne peso_kg e peso_differenza_kg '
      'aggiunte, dati intatti', () async {
    final colonne = await db.getTableColumns(db.tableControlli);
    expect(colonne, containsAll(['peso_kg', 'peso_differenza_kg']));
    expect(await (await db.database).getVersion(), 10);

    final vecchio = await dao.getById(1);
    expect(vecchio, isNotNull);
    expect(vecchio!['peso_kg'], isNull);
    expect(vecchio['peso_differenza_kg'], isNull);
    expect(vecchio['telaini_scorte'], 3);
  });

  test('la differenza del server resta in cache e si visualizza', () async {
    await dao.syncFromServer([
      _dettaglio(20, peso: '32.40', differenza: '1.20'),
      _dettaglio(21, peso: '30.00', differenza: '-2.40'),
      _dettaglio(22, peso: '31.00', differenza: '0.00'),
      _dettaglio(23, peso: '29.50'),
      _dettaglio(24),
    ]);

    String? testo(Map<String, dynamic>? r) =>
        PesoArnia.perVisualizzazione(r!['peso_kg'], r['peso_differenza_kg']);
    expect(testo(await dao.getById(20)), '32,4 kg (+1,2)');
    expect(testo(await dao.getById(21)), '30 kg (-2,4)');
    expect(testo(await dao.getById(22)), '31 kg (0)');
    expect(testo(await dao.getById(23)), '29,5 kg');
    expect(testo(await dao.getById(24)), isNull);
  });

  test('modifica offline del peso: la differenza vecchia sparisce', () async {
    await dao.syncFromServer([_dettaglio(30, peso: '32.40', differenza: '1.20')]);

    // Cambiano solo le note: la differenza resta valida.
    await dao.update(30, {'note': 'solo note'});
    expect((await dao.getById(30))!['peso_differenza_kg'], 1.2);

    // Cambia il peso: il server la ricalcolera' alla prossima sync.
    await dao.update(30, {'peso_kg': PesoArnia.parse('35'), 'data': '2026-11-20'});
    final riga = (await dao.getById(30))!;
    expect(riga['peso_kg'], 35.0);
    expect(riga['peso_differenza_kg'], isNull);
    expect(PesoArnia.perVisualizzazione(riga['peso_kg'], riga['peso_differenza_kg']),
        '35 kg');

    // La risposta del server alla modifica la riporta. Un aggiornamento
    // qualsiasi dal server invece non tocca la riga finche' e' da inviare.
    await dao.syncFromServer([_dettaglio(30, peso: '32.40', differenza: '1.20')]);
    expect((await dao.getById(30))!['peso_kg'], 35.0);
    await dao.syncFromServer([_dettaglio(30, peso: '35.00', differenza: '3.80')],
        sovrascriviPending: true);
    expect((await dao.getById(30))!['peso_differenza_kg'], 3.8);
  });

  test('il peso del server (stringa decimale) torna come numero', () async {
    await dao.syncFromServer([_dettaglio(2, peso: '31.20'), _dettaglio(3)]);

    expect((await dao.getById(2))!['peso_kg'], 31.2);
    expect((await dao.getById(3))!['peso_kg'], isNull);
    // In modifica il form lo ricarica senza zeri finali.
    expect(PesoArnia.perCampo((await dao.getById(2))!['peso_kg']), '31,2');
  });

  test('controllo offline: il peso resta in cache e parte con la sync',
      () async {
    await dao.insert({..._dettaglio(-5), 'peso_kg': PesoArnia.parse('28,45')});

    final pending = await dao.getPendingChanges();
    final riga = pending.firstWhere((r) => r['id'] == -5);
    expect(riga['peso_kg'], 28.45);
  });

  test('modifica offline: peso cambiato e poi tolto', () async {
    await dao.syncFromServer([_dettaglio(4, peso: '30.00')]);

    await dao.update(4, {'peso_kg': PesoArnia.parse('32,5')});
    expect((await dao.getById(4))!['peso_kg'], 32.5);
    expect((await dao.getById(4))!['sync_status'], 'pending');

    await dao.update(4, {'peso_kg': PesoArnia.parse('')});
    expect((await dao.getById(4))!['peso_kg'], isNull);
  });
}
