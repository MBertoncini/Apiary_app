import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:apiary_app/database/dao/controllo_arnia_dao.dart';
import 'package:apiary_app/database/database_helper.dart';

/// Il database locale finisce in una cartella temporanea, non nei documenti.
class _TempPathProvider extends PathProviderPlatform {
  _TempPathProvider(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

/// Riga della cache come la scrivevano le versioni con schema 9.
Map<String, dynamic> _riga(int id,
        {required String stato, int utente = 3, String username = 'prova'}) =>
    {
      'id': id,
      'colonia_id': 110,
      'arnia': 10,
      'arnia_numero': utente == 0 ? 0 : 10,
      'apiario_nome': utente == 0 ? '' : 'Prova',
      'apiario_id': utente == 0 ? 0 : 7,
      'data': '2026-12-01',
      'utente': utente,
      'utente_username': username,
      'telaini_scorte': 3,
      'telaini_covata': 4,
      'presenza_regina': 1,
      'sciamatura': 0,
      'problemi_sanitari': 0,
      'note': 'riga $id',
      'data_creazione': '2026-12-01T10:00:00',
      'regina_vista': 1,
      'uova_fresche': 1,
      'celle_reali': 0,
      'numero_celle_reali': 0,
      'regina_sostituita': 0,
      'telaini_config': null,
      'peso_kg': null,
      'peso_differenza_kg': null,
      'sync_status': stato,
      'last_updated': 0,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  final dao = ControlloArniaDao();
  final db = DatabaseHelper();

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('apiary_migr_test_');
    PathProviderPlatform.instance = _TempPathProvider(tempDir.path);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    // Database di un telefono con la versione precedente (schema 9).
    final vecchio = await databaseFactoryFfi.openDatabase(
      '${tempDir.path}${Platform.pathSeparator}apiario_manager.db',
      options: OpenDatabaseOptions(
        version: 9,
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
              peso_kg REAL, peso_differenza_kg REAL,
              sync_status TEXT NOT NULL, last_updated INTEGER NOT NULL
            )
          ''');
          // Controllo del server, gia' sincronizzato.
          await d.insert('controlli', _riga(120, stato: 'synced'));
          // Controllo del server modificato offline: resta positivo (PUT).
          await d.insert('controlli', _riga(121, stato: 'pending'));
          // Controlli creati offline con la versione vecchia: id
          // autoincrement positivi, senza utente.
          await d.insert(
              'controlli', _riga(122, stato: 'pending', utente: 0, username: ''));
          await d.insert(
              'controlli', _riga(123, stato: 'pending', utente: 0, username: ''));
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
      'schema 10: i controlli creati offline con id positivo passano a id '
      'negativo, gli altri restano', () async {
    expect(await (await db.database).getVersion(), 10);

    final rows = await (await db.database)
        .query(db.tableControlli, columns: ['id'], orderBy: 'id');
    expect(rows.map((r) => r['id']).toList(), [-123, -122, 120, 121]);

    // I dati dei controlli offline sono intatti e restano da inviare.
    final offline = (await dao.getById(-122))!;
    expect(offline['note'], 'riga 122');
    expect(offline['sync_status'], 'pending');
    expect(offline['presenza_regina'], isTrue);

    final pendenti = await dao.getPendingChanges();
    expect(pendenti.map((r) => r['id']).toSet(), {-123, -122, 121});
  });
}
