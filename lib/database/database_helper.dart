import 'dart:async';
import 'dart:io';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;

  static Database? _database;
  final String _databaseName = "apiario_manager.db";
  final int _databaseVersion = 10;

  // Tabelle
  final String tableApiari = 'apiari';
  final String tableArnie = 'arnie';
  final String tableColonie = 'colonie';   // FASE 3+4 — nuovo
  final String tableControlli = 'controlli';
  final String tableRegine = 'regine';
  final String tableFioriture = 'fioriture';
  final String tableTrattamenti = 'trattamenti';
  final String tableMelari = 'melari';
  final String tableSmielature = 'smielature';
  final String tableSyncStatus = 'sync_status';
  final String tableAnalisiTelaini = 'analisi_telaini';

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    Directory documentsDirectory = await getApplicationDocumentsDirectory();
    String path = join(documentsDirectory.path, _databaseName);
    return await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Tabella Apiari
    await db.execute('''
      CREATE TABLE $tableApiari (
        id INTEGER PRIMARY KEY,
        nome TEXT NOT NULL,
        posizione TEXT NOT NULL,
        latitudine REAL,
        longitudine REAL,
        note TEXT,
        monitoraggio_meteo INTEGER NOT NULL,
        proprietario INTEGER NOT NULL,
        proprietario_username TEXT NOT NULL,
        gruppo INTEGER,
        condiviso_con_gruppo INTEGER NOT NULL,
        visibilita_mappa TEXT NOT NULL,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL
      )
    ''');

    // Tabella Arnie
    await db.execute('''
      CREATE TABLE $tableArnie (
        id INTEGER PRIMARY KEY,
        apiario INTEGER NOT NULL,
        apiario_nome TEXT NOT NULL,
        numero INTEGER NOT NULL,
        colore TEXT NOT NULL,
        colore_hex TEXT NOT NULL,
        data_installazione TEXT NOT NULL,
        tipo_arnia TEXT NOT NULL DEFAULT 'dadant',
        note TEXT,
        attiva INTEGER NOT NULL,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (apiario) REFERENCES $tableApiari(id) ON DELETE CASCADE
      )
    ''');

    // Tabella Colonie
    await db.execute('''
      CREATE TABLE $tableColonie (
        id INTEGER PRIMARY KEY,
        apiario INTEGER NOT NULL,
        apiario_nome TEXT NOT NULL,
        arnia INTEGER,
        nucleo INTEGER,
        contenitore TEXT NOT NULL DEFAULT '',
        contenitore_numero INTEGER,
        data_inizio TEXT NOT NULL,
        data_fine TEXT,
        stato TEXT NOT NULL DEFAULT 'attiva',
        is_attiva INTEGER NOT NULL DEFAULT 1,
        motivo_fine TEXT,
        note_fine TEXT,
        note TEXT,
        colonia_origine INTEGER,
        colonia_successore INTEGER,
        data_creazione TEXT,
        n_controlli INTEGER,
        regina_attiva TEXT,
        sync_status TEXT NOT NULL DEFAULT 'synced',
        last_updated INTEGER NOT NULL
      )
    ''');

    // Tabella Controlli
    await db.execute('''
      CREATE TABLE $tableControlli (
        id INTEGER PRIMARY KEY,
        colonia_id INTEGER,
        arnia INTEGER,
        arnia_numero INTEGER,
        apiario_nome TEXT NOT NULL,
        apiario_id INTEGER NOT NULL,
        data TEXT NOT NULL,
        utente INTEGER NOT NULL,
        utente_username TEXT NOT NULL,
        telaini_scorte INTEGER NOT NULL,
        telaini_covata INTEGER NOT NULL,
        presenza_regina INTEGER NOT NULL,
        sciamatura INTEGER NOT NULL,
        data_sciamatura TEXT,
        note_sciamatura TEXT,
        problemi_sanitari INTEGER NOT NULL,
        note_problemi TEXT,
        note TEXT,
        data_creazione TEXT NOT NULL,
        regina_vista INTEGER NOT NULL,
        uova_fresche INTEGER NOT NULL,
        celle_reali INTEGER NOT NULL,
        numero_celle_reali INTEGER NOT NULL,
        regina_sostituita INTEGER NOT NULL,
        telaini_config TEXT,
        peso_kg REAL,
        peso_differenza_kg REAL,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (colonia_id) REFERENCES $tableColonie(id) ON DELETE SET NULL,
        FOREIGN KEY (arnia) REFERENCES $tableArnie(id) ON DELETE SET NULL
      )
    ''');

    // Tabella Regine
    await db.execute('''
      CREATE TABLE $tableRegine (
        id INTEGER PRIMARY KEY,
        arnia INTEGER NOT NULL,
        arnia_numero INTEGER NOT NULL,
        apiario_nome TEXT NOT NULL,
        apiario_id INTEGER NOT NULL,
        data_nascita TEXT,
        data_introduzione TEXT NOT NULL,
        origine TEXT NOT NULL,
        razza TEXT NOT NULL,
        regina_madre INTEGER,
        marcata INTEGER NOT NULL,
        codice_marcatura TEXT,
        colore_marcatura TEXT NOT NULL,
        fecondata INTEGER NOT NULL,
        selezionata INTEGER NOT NULL,
        docilita INTEGER,
        produttivita INTEGER,
        resistenza_malattie INTEGER,
        tendenza_sciamatura INTEGER,
        note TEXT,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (arnia) REFERENCES $tableArnie(id) ON DELETE CASCADE,
        FOREIGN KEY (regina_madre) REFERENCES $tableRegine(id) ON DELETE SET NULL
      )
    ''');

    // Tabella Fioriture
    await db.execute('''
      CREATE TABLE $tableFioriture (
        id INTEGER PRIMARY KEY,
        apiario INTEGER,
        apiario_nome TEXT,
        pianta TEXT NOT NULL,
        data_inizio TEXT NOT NULL,
        data_fine TEXT,
        latitudine REAL NOT NULL,
        longitudine REAL NOT NULL,
        raggio INTEGER,
        note TEXT,
        creatore INTEGER,
        creatore_username TEXT,
        is_active INTEGER NOT NULL,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (apiario) REFERENCES $tableApiari(id) ON DELETE SET NULL
      )
    ''');

    // Tabella Trattamenti
    await db.execute('''
      CREATE TABLE $tableTrattamenti (
        id INTEGER PRIMARY KEY,
        apiario INTEGER NOT NULL,
        apiario_nome TEXT NOT NULL,
        tipo_trattamento INTEGER NOT NULL,
        tipo_trattamento_nome TEXT NOT NULL,
        data_inizio TEXT NOT NULL,
        data_fine TEXT,
        data_fine_sospensione TEXT,
        stato TEXT NOT NULL,
        utente INTEGER NOT NULL,
        utente_username TEXT NOT NULL,
        note TEXT,
        blocco_covata_attivo INTEGER NOT NULL,
        data_inizio_blocco TEXT,
        data_fine_blocco TEXT,
        metodo_blocco TEXT,
        note_blocco TEXT,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (apiario) REFERENCES $tableApiari(id) ON DELETE CASCADE
      )
    ''');

    // Tabella arnie_trattamenti (many-to-many)
    await db.execute('''
      CREATE TABLE arnie_trattamenti (
        trattamento_id INTEGER NOT NULL,
        arnia_id INTEGER NOT NULL,
        PRIMARY KEY (trattamento_id, arnia_id),
        FOREIGN KEY (trattamento_id) REFERENCES $tableTrattamenti(id) ON DELETE CASCADE,
        FOREIGN KEY (arnia_id) REFERENCES $tableArnie(id) ON DELETE CASCADE
      )
    ''');

    // Tabella Melari
    await db.execute('''
      CREATE TABLE $tableMelari (
        id INTEGER PRIMARY KEY,
        colonia INTEGER,
        arnia INTEGER,
        arnia_numero INTEGER,
        apiario_id INTEGER,
        apiario_nome TEXT,
        numero_telaini INTEGER NOT NULL,
        posizione INTEGER NOT NULL,
        data_posizionamento TEXT NOT NULL,
        data_rimozione TEXT,
        stato TEXT NOT NULL,
        tipo_melario TEXT NOT NULL DEFAULT 'standard',
        stato_favi TEXT NOT NULL DEFAULT 'costruiti',
        escludi_regina INTEGER NOT NULL DEFAULT 1,
        peso_stimato REAL,
        note TEXT,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (arnia) REFERENCES $tableArnie(id) ON DELETE CASCADE
      )
    ''');

    // Tabella Smielature
    await db.execute('''
      CREATE TABLE $tableSmielature (
        id INTEGER PRIMARY KEY,
        data TEXT NOT NULL,
        apiario INTEGER NOT NULL,
        apiario_nome TEXT NOT NULL,
        quantita_miele REAL NOT NULL,
        tipo_miele TEXT NOT NULL,
        utente INTEGER NOT NULL,
        utente_username TEXT NOT NULL,
        note TEXT,
        data_registrazione TEXT NOT NULL,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (apiario) REFERENCES $tableApiari(id) ON DELETE CASCADE
      )
    ''');

    // Tabella melari_smielature (many-to-many)
    await db.execute('''
      CREATE TABLE melari_smielature (
        smielatura_id INTEGER NOT NULL,
        melario_id INTEGER NOT NULL,
        PRIMARY KEY (smielatura_id, melario_id),
        FOREIGN KEY (smielatura_id) REFERENCES $tableSmielature(id) ON DELETE CASCADE,
        FOREIGN KEY (melario_id) REFERENCES $tableMelari(id) ON DELETE CASCADE
      )
    ''');

    // Tabella Analisi Telaini
    await db.execute('''
      CREATE TABLE $tableAnalisiTelaini (
        id INTEGER PRIMARY KEY,
        arnia INTEGER NOT NULL,
        arnia_numero INTEGER,
        numero_telaino INTEGER NOT NULL,
        facciata TEXT NOT NULL,
        data TEXT,
        conteggio_api INTEGER NOT NULL DEFAULT 0,
        conteggio_regine INTEGER NOT NULL DEFAULT 0,
        conteggio_fuchi INTEGER NOT NULL DEFAULT 0,
        conteggio_celle_reali INTEGER NOT NULL DEFAULT 0,
        confidence_media REAL NOT NULL DEFAULT 0.0,
        note TEXT,
        immagine TEXT,
        utente INTEGER,
        utente_username TEXT,
        data_registrazione TEXT,
        sync_status TEXT NOT NULL,
        last_updated INTEGER NOT NULL,
        FOREIGN KEY (arnia) REFERENCES $tableArnie(id) ON DELETE CASCADE
      )
    ''');

    // Tabella Stato Sincronizzazione
    await db.execute('''
      CREATE TABLE $tableSyncStatus (
        entity_name TEXT PRIMARY KEY,
        last_sync TEXT NOT NULL
      )
    ''');

    // Inizializza tabella di stato sincronizzazione
    final entities = [
      'apiari', 'arnie', 'colonie', 'controlli', 'regine',
      'fioriture', 'trattamenti', 'melari', 'smielature'
    ];
    
    final batch = db.batch();
    for (var entity in entities) {
      batch.insert(tableSyncStatus, {
        'entity_name': entity,
        'last_sync': DateTime.now().toIso8601String()
      });
    }
    await batch.commit();
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Gestione aggiornamenti schema per future versioni
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE $tableAnalisiTelaini (
          id INTEGER PRIMARY KEY,
          arnia INTEGER NOT NULL,
          arnia_numero INTEGER,
          numero_telaino INTEGER NOT NULL,
          facciata TEXT NOT NULL,
          data TEXT,
          conteggio_api INTEGER NOT NULL DEFAULT 0,
          conteggio_regine INTEGER NOT NULL DEFAULT 0,
          conteggio_fuchi INTEGER NOT NULL DEFAULT 0,
          conteggio_celle_reali INTEGER NOT NULL DEFAULT 0,
          confidence_media REAL NOT NULL DEFAULT 0.0,
          note TEXT,
          immagine TEXT,
          utente INTEGER,
          utente_username TEXT,
          data_registrazione TEXT,
          sync_status TEXT NOT NULL,
          last_updated INTEGER NOT NULL,
          FOREIGN KEY (arnia) REFERENCES $tableArnie(id) ON DELETE CASCADE
        )
      ''');
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE $tableControlli ADD COLUMN telaini_config TEXT;'
      );
    }
    if (oldVersion < 4) {
      await db.execute(
        "ALTER TABLE $tableArnie ADD COLUMN tipo_arnia TEXT NOT NULL DEFAULT 'dadant';"
      );
    }
    if (oldVersion < 5) {
      // Crea la tabella colonie (nuova in FASE 3+4)
      await db.execute('''
        CREATE TABLE IF NOT EXISTS $tableColonie (
          id INTEGER PRIMARY KEY,
          apiario INTEGER NOT NULL,
          apiario_nome TEXT NOT NULL,
          arnia INTEGER,
          nucleo INTEGER,
          contenitore TEXT NOT NULL DEFAULT '',
          contenitore_numero INTEGER,
          data_inizio TEXT NOT NULL,
          data_fine TEXT,
          stato TEXT NOT NULL DEFAULT 'attiva',
          is_attiva INTEGER NOT NULL DEFAULT 1,
          motivo_fine TEXT,
          note_fine TEXT,
          note TEXT,
          colonia_origine INTEGER,
          colonia_successore INTEGER,
          data_creazione TEXT,
          n_controlli INTEGER,
          sync_status TEXT NOT NULL DEFAULT 'synced',
          last_updated INTEGER NOT NULL
        )
      ''');
      // Aggiunge colonia_id alla tabella controlli esistente (non distruttivo)
      try {
        await db.execute(
          'ALTER TABLE $tableControlli ADD COLUMN colonia_id INTEGER;'
        );
      } catch (_) {
        // colonna già presente (es. fresh install su v5): ignora
      }
      // Rende arnia_numero e arnia nullable (SQLite non supporta ALTER COLUMN,
      // ma i nuovi record possono già avere null grazie ai DEFAULT)
    }
    if (oldVersion < 6) {
      // Aggiunge colonna regina_attiva (JSON) alla tabella colonie
      try {
        await db.execute(
          'ALTER TABLE $tableColonie ADD COLUMN regina_attiva TEXT;'
        );
      } catch (_) {
        // colonna già presente (es. fresh install su v6): ignora
      }
    }
    if (oldVersion < 7) {
      // Allinea tabella melari al modello aggiornato (colonia FK + campi extra).
      // SQLite non supporta ALTER COLUMN: le colonne NOT NULL preesistenti
      // (arnia, arnia_numero, apiario_id, apiario_nome) restano tali sui vecchi
      // install, ma i nuovi campi sono additivi e non rompono il sync.
      final toAdd = <String, String>{
        'colonia': 'INTEGER',
        'tipo_melario': "TEXT NOT NULL DEFAULT 'standard'",
        'stato_favi': "TEXT NOT NULL DEFAULT 'costruiti'",
        'escludi_regina': 'INTEGER NOT NULL DEFAULT 1',
        'peso_stimato': 'REAL',
      };
      for (final entry in toAdd.entries) {
        try {
          await db.execute(
            'ALTER TABLE $tableMelari ADD COLUMN ${entry.key} ${entry.value};'
          );
        } catch (_) {
          // colonna già presente: ignora
        }
      }
    }
    if (oldVersion < 8) {
      // Peso dell'arnia nel controllo (facoltativo, kg). Il server lo invia
      // come stringa decimale: con affinita' REAL SQLite lo salva come numero.
      try {
        await db.execute(
          'ALTER TABLE $tableControlli ADD COLUMN peso_kg REAL;'
        );
      } catch (_) {
        // colonna già presente: ignora
      }
    }
    if (oldVersion < 9) {
      // Differenza di peso dal controllo precedente: la calcola il server
      // (sola lettura), la cache la conserva per mostrarla anche offline.
      try {
        await db.execute(
          'ALTER TABLE $tableControlli ADD COLUMN peso_differenza_kg REAL;'
        );
      } catch (_) {
        // colonna già presente: ignora
      }
    }
    if (oldVersion < 10) {
      // I controlli creati offline dalle versioni precedenti hanno un id
      // locale POSITIVO (autoincrement), che la sync scambierebbe per l'id di
      // un controllo del server (PUT sul controllo di un altro). Da ora gli
      // id locali sono negativi: si spostano quelli vecchi. Si riconoscono
      // perche' non hanno l'utente, che arriva solo dal server; quelli
      // del server modificati offline lo hanno e restano positivi (PUT).
      await db.execute('''
        UPDATE $tableControlli SET id = -id
        WHERE id > 0 AND sync_status = 'pending'
          AND utente = 0 AND utente_username = ''
          AND NOT EXISTS (
            SELECT 1 FROM $tableControlli c2 WHERE c2.id = -$tableControlli.id
          )
      ''');
    }
  }

  // Metodi CRUD generici
  Future<int> insert(String table, Map<String, dynamic> data) async {
    data['sync_status'] = 'pending';
    data['last_updated'] = DateTime.now().millisecondsSinceEpoch;
    Database db = await database;
    return await db.insert(table, data, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> query(String table, {
    String? where,
    List<dynamic>? whereArgs,
    String? orderBy,
    int? limit,
  }) async {
    Database db = await database;
    return await db.query(
      table,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
      limit: limit,
    );
  }

  Future<int> update(String table, Map<String, dynamic> data, String where, List<dynamic> whereArgs) async {
    data['sync_status'] = 'pending';
    data['last_updated'] = DateTime.now().millisecondsSinceEpoch;
    Database db = await database;
    return await db.update(table, data, where: where, whereArgs: whereArgs);
  }

  Future<int> delete(String table, String where, List<dynamic> whereArgs) async {
    Database db = await database;
    return await db.delete(table, where: where, whereArgs: whereArgs);
  }

  // Metodi specifici per la sincronizzazione
  Future<void> updateSyncStatus(String entityName, String lastSync) async {
    Database db = await database;
    await db.update(
      tableSyncStatus,
      {'last_sync': lastSync},
      where: 'entity_name = ?',
      whereArgs: [entityName],
    );
  }

  Future<String?> getLastSyncTime(String entityName) async {
    Database db = await database;
    List<Map<String, dynamic>> result = await db.query(
      tableSyncStatus,
      where: 'entity_name = ?',
      whereArgs: [entityName],
    );
    
    if (result.isNotEmpty) {
      return result.first['last_sync'];
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> getPendingChanges(String table) async {
    Database db = await database;
    return await db.query(
      table,
      where: 'sync_status = ?',
      whereArgs: ['pending'],
    );
  }

  Future<void> markSynced(String table, int id) async {
    Database db = await database;
    await db.update(
      table,
      {'sync_status': 'synced'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> batchInsertOrUpdate(String table, List<Map<String, dynamic>> records) async {
    final db = await database;
    final batch = db.batch();
    
    for (final record in records) {
      record['sync_status'] = 'synced';
      record['last_updated'] = DateTime.now().millisecondsSinceEpoch;
      
      // Check if record exists
      final List<Map<String, dynamic>> existing = await db.query(
        table, 
        where: 'id = ?', 
        whereArgs: [record['id']]
      );
      
      if (existing.isNotEmpty) {
        batch.update(
          table, 
          record, 
          where: 'id = ?', 
          whereArgs: [record['id']]
        );
      } else {
        batch.insert(table, record);
      }
    }
    
    await batch.commit(noResult: true);
  }
  
  // Metodi per transazioni
  Future<T> inTransaction<T>(Future<T> Function(Transaction txn) action) async {
    final db = await database;
    return await db.transaction(action);
  }

  /// Returns the set of column names actually present in [table].
  /// Used by DAOs to strip server fields that don't exist in the local schema yet.
  Future<Set<String>> getTableColumns(String table) async {
    final db = await database;
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.map((r) => r['name'] as String).toSet();
  }

  /// Elimina le righe già sincronizzate che il server non restituisce più,
  /// cioè quelle cancellate altrove (per esempio dalla dashboard web).
  ///
  /// Le sincronizzazioni fanno solo insert/update: senza questa pulizia un
  /// record eliminato sul server resterebbe per sempre nella cache locale.
  /// Le righe `pending` (modifiche locali non ancora inviate) non si toccano.
  ///
  /// [scopeWhere]/[scopeArgs] restringono la pulizia al sottoinsieme che la
  /// risposta del server copre davvero (es. i controlli di una sola arnia):
  /// fuori da quel perimetro l'assenza di un id non significa che sia stato
  /// eliminato. Restituisce il numero di righe eliminate.
  Future<int> deleteSyncedMissing(
    String table,
    Iterable<dynamic> serverIds, {
    String? scopeWhere,
    List<Object?> scopeArgs = const [],
  }) async {
    final db = await database;
    final keep = serverIds.whereType<num>().map((id) => id.toInt()).toSet();
    final where = scopeWhere == null
        ? "sync_status = 'synced'"
        : "sync_status = 'synced' AND ($scopeWhere)";
    final rows = await db.query(table,
        columns: ['id'], where: where, whereArgs: scopeArgs);
    final stale = rows
        .map((r) => r['id'])
        .whereType<int>()
        .where((id) => !keep.contains(id))
        .toList();

    // A blocchi, per restare sotto il limite di parametri di SQLite (999).
    const chunkSize = 500;
    for (var i = 0; i < stale.length; i += chunkSize) {
      final chunk = stale.sublist(
          i, i + chunkSize > stale.length ? stale.length : i + chunkSize);
      await db.delete(
        table,
        where: 'id IN (${List.filled(chunk.length, '?').join(',')})',
        whereArgs: chunk,
      );
    }
    return stale.length;
  }

  // Metodi di pulizia
  Future<void> clearSyncedData(Duration olderThan) async {
    final db = await database;
    final cutoffTime = DateTime.now().subtract(olderThan).millisecondsSinceEpoch;
    
    final tables = [
      tableApiari, tableArnie, tableControlli, tableRegine,
      tableFioriture, tableTrattamenti, tableMelari, tableSmielature,
      tableAnalisiTelaini
    ];
    
    for (final table in tables) {
      await db.delete(
        table,
        where: 'sync_status = ? AND last_updated < ?',
        whereArgs: ['synced', cutoffTime],
      );
    }
  }
}