import '../database_helper.dart';

class ControlloArniaDao {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  // SQLite stores booleans as INTEGER 0/1; convert them back to Dart bool.
  static const _boolFields = {
    'presenza_regina', 'sciamatura', 'problemi_sanitari',
    'regina_vista', 'uova_fresche', 'celle_reali', 'regina_sostituita',
  };

  static Map<String, dynamic> _convertFromSql(Map<String, dynamic> r) {
    final m = Map<String, dynamic>.from(r);
    for (final f in _boolFields) {
      final v = m[f];
      if (v is int) m[f] = v != 0;
    }
    // Mappa colonia_id (SQLite) -> colonia (Modello/API)
    if (m.containsKey('colonia_id')) {
      m['colonia'] = m['colonia_id'];
    }
    return m;
  }

  /// Salva un controllo creato sul telefono e non ancora inviato al server.
  ///
  /// Senza `id` ne riceve uno locale NEGATIVO: gli id positivi sono quelli
  /// del server, e un id positivo inventato qui verrebbe scambiato per un
  /// controllo esistente (PUT sul controllo di qualcun altro). La sync lo
  /// invia con POST e poi lo sostituisce con la riga del server.
  Future<int> insert(Map<String, dynamic> controlloDati) async {
    final d = Map<String, dynamic>.from(controlloDati);
    // Mappa colonia (Modello/API) -> colonia_id (SQLite)
    if (d.containsKey('colonia') && d['colonia'] != null) {
      d['colonia_id'] = d['colonia'];
    }

    // Strip any fields not present in the current SQLite schema before inserting.
    final knownColumns = await _dbHelper.getTableColumns(_dbHelper.tableControlli);
    final filtered = Map<String, dynamic>.fromEntries(
      d.entries.where((e) => knownColumns.contains(e.key)),
    );
    filtered['id'] ??= await _prossimoIdLocale();
    filtered['sync_status'] = 'pending';
    filtered['last_updated'] = DateTime.now().millisecondsSinceEpoch;

    final id = await _dbHelper.insert(
      _dbHelper.tableControlli,
      filtered,
    );
    if (filtered['peso_kg'] != null) {
      await _azzeraDifferenzeSuccessive(
          filtered['arnia'], id, [filtered['data']]);
    }
    return id;
  }

  /// Id locale negativo mai usato prima: meno i millisecondi attuali (come le
  /// analisi telaini), o uno meno del piu' basso gia' in cache. Non si
  /// riusa un id di un controllo gia' sincronizzato: una schermata aperta da
  /// prima potrebbe ancora riferirsi a quello.
  Future<int> _prossimoIdLocale() async {
    final db = await _dbHelper.database;
    final r = await db
        .rawQuery('SELECT MIN(id) AS m FROM ${_dbHelper.tableControlli}');
    final min = (r.first['m'] as int?) ?? 0;
    final daOrologio = -DateTime.now().millisecondsSinceEpoch;
    return min <= daOrologio ? min - 1 : daOrologio;
  }

  /// La differenza di peso la calcola il server rispetto al controllo
  /// precedente (per data) della stessa arnia che ha un peso. Quando un
  /// controllo cambia peso o data offline, quella del controllo con peso che
  /// lo segue non vale piu': si toglie dalla cache (senza toccare lo stato di
  /// sincronizzazione) e torna giusta al prossimo aggiornamento dal server.
  Future<void> _azzeraDifferenzeSuccessive(
      Object? arnia, int idModificato, List<Object?> date) async {
    if (arnia == null) return;
    final db = await _dbHelper.database;
    for (final data in date.whereType<String>().toSet()) {
      final succ = await db.query(
        _dbHelper.tableControlli,
        columns: ['id'],
        where: 'arnia = ? AND id != ? AND peso_kg IS NOT NULL AND data >= ?',
        whereArgs: [arnia, idModificato, data],
        orderBy: 'data ASC, id ASC',
        limit: 1,
      );
      if (succ.isEmpty) continue;
      await db.update(
        _dbHelper.tableControlli,
        {'peso_differenza_kg': null},
        where: 'id = ?',
        whereArgs: [succ.first['id']],
      );
    }
  }

  Future<int> update(int id, Map<String, dynamic> controlloDati) async {
    final d = Map<String, dynamic>.from(controlloDati);
    // Mappa colonia (Modello/API) -> colonia_id (SQLite)
    if (d.containsKey('colonia') && d['colonia'] != null) {
      d['colonia_id'] = d['colonia'];
    }

    final prima = await _dbHelper.query(_dbHelper.tableControlli,
        where: 'id = ?', whereArgs: [id]);
    final vecchio = prima.isEmpty ? null : prima.first;
    double? kg(Object? v) =>
        v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
    final pesoCambiato = d.containsKey('peso_kg') &&
        (vecchio == null || kg(vecchio['peso_kg']) != kg(d['peso_kg']));
    final dataCambiata = d.containsKey('data') &&
        (vecchio == null || vecchio['data'] != d['data']);

    // La differenza di peso la calcola il server: se cambiano peso o data
    // quella in cache non vale piu' e torna dal server alla prossima sync.
    if ((pesoCambiato || dataCambiata) &&
        !d.containsKey('peso_differenza_kg')) {
      d['peso_differenza_kg'] = null;
    }
    if (vecchio != null && (pesoCambiato || dataCambiata)) {
      await _azzeraDifferenzeSuccessive(
          d['arnia'] ?? vecchio['arnia'], id, [vecchio['data'], d['data']]);
    }

    // Aggiorna lo stato di sincronizzazione e il timestamp
    d['sync_status'] = 'pending';
    d['last_updated'] = DateTime.now().millisecondsSinceEpoch;
    
    // Filtra campi non presenti nello schema
    final knownColumns = await _dbHelper.getTableColumns(_dbHelper.tableControlli);
    final filtered = Map<String, dynamic>.fromEntries(
      d.entries.where((e) => knownColumns.contains(e.key)),
    );

    return await _dbHelper.update(
      _dbHelper.tableControlli,
      filtered,
      'id = ?',
      [id],
    );
  }

  Future<Map<String, dynamic>?> getById(int id) async {
    final List<Map<String, dynamic>> maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isEmpty) return null;
    return _convertFromSql(maps.first);
  }

  // ── Query per Colonia (FK primario post-refactor) ─────────────────────────

  Future<List<Map<String, dynamic>>> getByColonia(int coloniaId) async {
    final maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'colonia_id = ?',
      whereArgs: [coloniaId],
      orderBy: 'data DESC',
    );
    return maps.map(_convertFromSql).toList();
  }

  Future<List<Map<String, dynamic>>> getRecentByColonia(int coloniaId, {int days = 30}) async {
    final date    = DateTime.now().subtract(Duration(days: days));
    final dateStr = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'colonia_id = ? AND data >= ?',
      whereArgs: [coloniaId, dateStr],
      orderBy: 'data DESC',
    );
    return maps.map(_convertFromSql).toList();
  }

  Future<Map<String, dynamic>?> getLatestByColonia(int coloniaId) async {
    final maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'colonia_id = ?',
      whereArgs: [coloniaId],
      orderBy: 'data DESC',
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return _convertFromSql(maps.first);
  }

  // ── Query legacy per Arnia (mantenuti per compatibilità) ──────────────────

  Future<List<Map<String, dynamic>>> getByArnia(int arniaId) async {
    final List<Map<String, dynamic>> maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'arnia = ?',
      whereArgs: [arniaId],
      orderBy: 'data DESC',
    );
    return maps.map(_convertFromSql).toList();
  }

  Future<List<Map<String, dynamic>>> getRecentByArnia(int arniaId, {int days = 30}) async {
    final date    = DateTime.now().subtract(Duration(days: days));
    final dateStr = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final List<Map<String, dynamic>> maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'arnia = ? AND data >= ?',
      whereArgs: [arniaId, dateStr],
      orderBy: 'data DESC',
    );
    return maps.map(_convertFromSql).toList();
  }

  Future<Map<String, dynamic>?> getLatestByArnia(int arniaId) async {
    final List<Map<String, dynamic>> maps = await _dbHelper.query(
      _dbHelper.tableControlli,
      where: 'arnia = ?',
      whereArgs: [arniaId],
      orderBy: 'data DESC',
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return _convertFromSql(maps.first);
  }

  /// Controlli creati o modificati offline e non ancora inviati, con i bool
  /// convertiti. Le mappe sono copie modificabili (quelle di sqflite no).
  Future<List<Map<String, dynamic>>> getPendingChanges() async {
    final rows = await _dbHelper.getPendingChanges(_dbHelper.tableControlli);
    return rows.map(_convertFromSql).toList();
  }

  Future<void> markSynced(int id) async {
    await _dbHelper.markSynced(_dbHelper.tableControlli, id);
  }

  /// Registra la risposta del server alla sync della riga [idLocale]
  /// (POST per un id negativo, PUT per uno positivo).
  ///
  /// Di norma la riga locale viene sostituita da quella del server, che per
  /// un controllo nato offline ha l'id definitivo. Se pero' la riga e' stata
  /// modificata di nuovo mentre la richiesta era in volo ([lastUpdatedInviato]
  /// diverso), la modifica nuova resta `pending` (con l'id del server, cosi'
  /// la prossima sync fa PUT) e non viene sovrascritta.
  Future<void> confermaInvio(
    int idLocale,
    Map<String, dynamic> server, {
    Object? lastUpdatedInviato,
  }) async {
    final db = await _dbHelper.database;
    final ora = await db.query(_dbHelper.tableControlli,
        columns: ['last_updated'], where: 'id = ?', whereArgs: [idLocale]);
    final modificataNelFrattempo = ora.isNotEmpty &&
        lastUpdatedInviato != null &&
        ora.first['last_updated'] != lastUpdatedInviato;
    if (modificataNelFrattempo) {
      if (idLocale != server['id']) {
        await db.update(_dbHelper.tableControlli, {'id': server['id']},
            where: 'id = ?', whereArgs: [idLocale]);
      }
      return;
    }
    if (idLocale != server['id']) await delete(idLocale);
    await syncFromServer([server], sovrascriviPending: true);
  }

  /// Scrive in cache i controlli ricevuti dal server.
  ///
  /// Le righe locali ancora `pending` (modifiche offline non inviate) non si
  /// sovrascrivono: altrimenti un aggiornamento dal server cancellerebbe la
  /// modifica prima che la sync riesca a inviarla. [sovrascriviPending] serve
  /// solo per la risposta del server alla modifica stessa.
  Future<void> syncFromServer(
    List<Map<String, dynamic>> records, {
    bool sovrascriviPending = false,
  }) async {
    if (!sovrascriviPending && records.isNotEmpty) {
      final pendenti = (await _dbHelper.getPendingChanges(
              _dbHelper.tableControlli))
          .map((r) => r['id'])
          .toSet();
      if (pendenti.isNotEmpty) {
        records =
            records.where((r) => !pendenti.contains(r['id'])).toList();
      }
    }
    // Filter out any server fields not present in the local SQLite schema.
    // This prevents DatabaseException when the backend adds new columns before
    // the app's schema is migrated (e.g. telaini_config on schema v2).
    final knownColumns = await _dbHelper.getTableColumns(_dbHelper.tableControlli);
    final filtered = records
        .map((r) {
          final map = Map<String, dynamic>.from(r);
          // Mappa colonia (API) -> colonia_id (SQLite)
          if (map.containsKey('colonia') && map['colonia'] != null) {
            map['colonia_id'] = map['colonia'];
          }
          return Map<String, dynamic>.fromEntries(
            map.entries.where((e) => knownColumns.contains(e.key)),
          );
        })
        .toList();
    await _dbHelper.batchInsertOrUpdate(_dbHelper.tableControlli, filtered);
  }

  /// Allinea la cache all'elenco COMPLETO restituito dal server: aggiorna i
  /// record ricevuti ed elimina quelli già sincronizzati che non ci sono più
  /// (cancellati altrove, per esempio dal web). Con [scopeWhere] la pulizia
  /// si limita al perimetro coperto dalla risposta.
  Future<void> replaceFromServer(
    List<Map<String, dynamic>> records, {
    String? scopeWhere,
    List<Object?> scopeArgs = const [],
  }) async {
    await syncFromServer(records);
    await _dbHelper.deleteSyncedMissing(
      _dbHelper.tableControlli,
      records.map((r) => r['id']),
      scopeWhere: scopeWhere,
      scopeArgs: scopeArgs,
    );
  }

  /// [replaceFromServer] per la risposta di `GET /arnie/{id}/controlli/`, che
  /// copre solo gli ultimi [days] giorni: i controlli più vecchi restano.
  Future<void> replaceArniaFromServer(
    int arniaId,
    List<Map<String, dynamic>> records, {
    int days = 90,
  }) async {
    // Un giorno di margine per non toccare i controlli al confine della
    // finestra (il server la calcola con il proprio fuso orario).
    final since = DateTime.now().subtract(Duration(days: days - 1));
    final sinceStr = '${since.year}-${since.month.toString().padLeft(2, '0')}'
        '-${since.day.toString().padLeft(2, '0')}';
    await replaceFromServer(
      records,
      scopeWhere: 'arnia = ? AND data >= ?',
      scopeArgs: [arniaId, sinceStr],
    );
  }

  /// [replaceFromServer] per la risposta di
  /// `GET /apiari/{id}/controlli/?detail=1`, che copre gli ultimi [days]
  /// giorni di tutte le arnie [arniaIds] dell'apiario.
  Future<void> replaceArnieFromServer(
    List<int> arniaIds,
    List<Map<String, dynamic>> records, {
    int days = 90,
  }) async {
    if (arniaIds.isEmpty) {
      await syncFromServer(records);
      return;
    }
    final since = DateTime.now().subtract(Duration(days: days - 1));
    final sinceStr = '${since.year}-${since.month.toString().padLeft(2, '0')}'
        '-${since.day.toString().padLeft(2, '0')}';
    final placeholders = List.filled(arniaIds.length, '?').join(', ');
    await replaceFromServer(
      records,
      scopeWhere: 'arnia IN ($placeholders) AND data >= ?',
      scopeArgs: [...arniaIds, sinceStr],
    );
  }

  /// [replaceFromServer] per la risposta di `GET /colonie/{id}/controlli/`,
  /// che restituisce tutti i controlli della colonia.
  Future<void> replaceColoniaFromServer(
    int coloniaId,
    List<Map<String, dynamic>> records,
  ) =>
      replaceFromServer(
        records,
        scopeWhere: 'colonia_id = ?',
        scopeArgs: [coloniaId],
      );

  Future<int> delete(int id) async {
    return await _dbHelper.delete(
      _dbHelper.tableControlli,
      'id = ?',
      [id],
    );
  }
}