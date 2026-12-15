import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../constants/api_constants.dart';
import '../services/api_service.dart';
import '../database/dao/controllo_arnia_dao.dart';

class ControlloService {
  final ApiService _apiService;
  final ControlloArniaDao _controlloDao = ControlloArniaDao();
  final Future<bool> Function() _isOnline;

  /// [isOnline] serve ai test; di default si chiede a connectivity_plus.
  ControlloService(this._apiService, {Future<bool> Function()? isOnline})
      : _isOnline = isOnline ?? _connessioneDisponibile;

  static Future<bool> _connessioneDisponibile() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r != ConnectivityResult.none;
    } catch (e) {
      debugPrint('Stato della connessione non disponibile: $e');
      return false;
    }
  }

  // Salva un controllo (online o offline)
  Future<Map<String, dynamic>> saveControllo(Map<String, dynamic> data) async {
    bool isOnline = await _isOnline();

    if (isOnline) {
      try {
        // Online - prova a salvare direttamente al server
        final response = await _apiService.post(ApiConstants.controlliUrl, data);
        
        // Salva anche localmente
        await _controlloDao.syncFromServer([response]);
        
        return response;
      } catch (e) {
        // Fallback al salvataggio offline se l'API fallisce
        debugPrint('Errore salvataggio online, uso offline: $e');
        final offlineData = _prepareOfflineData(data);
        final id = await _controlloDao.insert(offlineData);

        // Crea una versione con ID locale per l'UI
        offlineData['id'] = id;
        offlineData['sync_status'] = 'pending';

        return offlineData;
      }
    } else {
      // Offline - salva localmente
      final offlineData = _prepareOfflineData(data);
      final id = await _controlloDao.insert(offlineData);
      
      // Crea una versione con ID locale per l'UI
      offlineData['id'] = id;
      offlineData['sync_status'] = 'pending';

      return offlineData;
    }
  }

  /// Prepara i dati per l'inserimento offline assicurando che
  /// tutti i campi NOT NULL abbiano un valore di default.
  Map<String, dynamic> _prepareOfflineData(Map<String, dynamic> data) {
    final d = Map<String, dynamic>.from(data);
    d['arnia_numero'] = d['arnia_numero'] ?? 0;
    d['apiario_nome'] = d['apiario_nome'] ?? '';
    d['apiario_id'] = d['apiario_id'] ?? 0;
    d['utente'] = d['utente'] ?? 0;
    d['utente_username'] = d['utente_username'] ?? '';
    d['data_creazione'] = d['data_creazione'] ?? DateTime.now().toIso8601String();
    return d;
  }

  // Aggiorna un controllo esistente (online o offline)
  Future<Map<String, dynamic>> updateControllo(int id, Map<String, dynamic> data) async {
    id = _idAttuale(id);
    bool isOnline = await _isOnline();

    if (id < 0) {
      // Controllo creato offline e mai arrivato al server: non esiste un
      // /controlli/<id>/ da aggiornare. Si modifica la riga locale, che la
      // sync invia poi con POST (subito, se c'e' rete).
      await _controlloDao.update(id, data);
      if (isOnline) await syncPendingControlli();
      data['id'] = id;
      data['sync_status'] = 'pending';
      return data;
    }

    if (isOnline) {
      try {
        // Online - prova ad aggiornare sul server
        final response = await _apiService.put('${ApiConstants.controlliUrl}$id/', data);

        // Aggiorna anche localmente (anche se la riga era in attesa di sync:
        // questa e' la versione appena salvata sul server).
        await _controlloDao.syncFromServer([response], sovrascriviPending: true);

        return response;
      } catch (e) {
        // Fallback al salvataggio offline se l'API fallisce
        debugPrint('Errore aggiornamento online, uso offline: $e');
        await _controlloDao.update(id, data);
        
        // Ritorna i dati aggiornati con stato di sincronizzazione
        data['id'] = id;
        data['sync_status'] = 'pending';
        
        return data;
      }
    } else {
      // Offline - aggiorna localmente
      await _controlloDao.update(id, data);
      
      // Ritorna i dati aggiornati con stato di sincronizzazione
      data['id'] = id;
      data['sync_status'] = 'pending';
      
      return data;
    }
  }
  
  // Ottieni un controllo per ID (locale o remoto)
  Future<Map<String, dynamic>?> getControlloById(int id) async {
    id = _idAttuale(id);
    // Prima prova a recuperare localmente
    final localControllo = await _controlloDao.getById(id);
    
    // Verifica connettività solo se necessario
    if (localControllo == null && id > 0) {
      bool isOnline = await _isOnline();

      if (isOnline) {
        try {
          // Recupera dal server
          final remoteControllo = await _apiService.get('${ApiConstants.controlliUrl}$id/');
          
          // Salva localmente per uso futuro
          await _controlloDao.syncFromServer([remoteControllo]);
          
          return remoteControllo;
        } catch (e) {
          debugPrint('Errore nel recupero del controllo: $e');
          return null;
        }
      }
    }
    
    return localControllo;
  }
  
  /// Finestra di default del server per `GET /arnie/{id}/controlli/`.
  static const int giorniRecenti = 90;

  /// Finestra che copre tutto lo storico (il server accetta solo `days`).
  static const int giorniStoricoCompleto = 36500;

  /// Controlli di un'arnia: prima la cache locale, poi il server.
  ///
  /// Il server restituisce solo gli ultimi [days] giorni (default 90): per
  /// scaricare anche quelli più vecchi passare [giorniStoricoCompleto].
  /// Una volta scaricati restano nella cache e compaiono anche dopo.
  Future<List<Map<String, dynamic>>> getControlliByArnia(
    int arniaId, {
    int days = giorniRecenti,
  }) async {
    // Prima recupera i dati locali
    debugPrint('Inizio caricamento controlli per arnia $arniaId');
    List<Map<String, dynamic>> localControlli = await _controlloDao.getByArnia(arniaId);
    debugPrint('Dati locali caricati: ${localControlli.length} controlli');
    
    bool isOnline = await _isOnline();

    if (isOnline) {
      try {
        // Prima si inviano le modifiche offline: la risposta del server le
        // contiene gia', e quelle che non partono restano in cache.
        await syncPendingControlli();

        // Recupera dal server
        final url = '${ApiConstants.arnieUrl}$arniaId/controlli/?days=$days';
        debugPrint('Chiamata API: $url');
        final response = await _apiService.get(url);
        debugPrint('Risposta API ricevuta di tipo: ${response.runtimeType}');
        
        List<Map<String, dynamic>> remoteControlli = [];
        
        if (response is List) {
          debugPrint('Risposta è una lista di lunghezza: ${response.length}');
          remoteControlli = List<Map<String, dynamic>>.from(response);
        } else if (response is Map && response['results'] != null) {
          debugPrint('Risposta è un oggetto con campo "results" di lunghezza: ${response['results'].length}');
          remoteControlli = List<Map<String, dynamic>>.from(response['results']);
        } else {
          debugPrint('Formato risposta non riconosciuto!');
        }
        
        // Allinea il database locale, anche quando la lista è vuota: i
        // controlli eliminati dal web devono sparire anche qui.
        if (_isCompleteList(response)) {
          await _controlloDao.replaceArniaFromServer(arniaId, remoteControlli,
              days: days);
        } else {
          await _controlloDao.syncFromServer(remoteControlli);
        }
        debugPrint('Sincronizzati ${remoteControlli.length} controlli');

        localControlli = await _controlloDao.getByArnia(arniaId);
        debugPrint('Dati locali dopo sincronizzazione: ${localControlli.length}');

        return localControlli;
      } catch (e) {
        debugPrint('Errore nel recupero controlli dal server: $e');
        // Fallback ai dati locali
      }
    } else {
      debugPrint('Dispositivo offline, usando solo dati locali');
    }
    
    return localControlli;
  }
  
  /// Allinea la cache dei controlli di tutte le arnie di un apiario con UNA
  /// sola richiesta (`GET /apiari/{id}/controlli/?detail=1`).
  ///
  /// Restituisce `false` quando il server non supporta ancora `detail=1`
  /// (risponde con i campi ridotti) o non restituisce l'elenco intero: in
  /// quel caso il chiamante deve ripiegare su [getControlliByArnia] arnia per
  /// arnia. In quel caso la cache non viene toccata.
  ///
  /// Gli errori di rete o del server vengono rilanciati: ripiegare con una
  /// richiesta per arnia su un server che non risponde moltiplicherebbe solo
  /// le attese, e la cache locale resta valida fino al prossimo aggiornamento.
  Future<bool> syncControlliByApiario(
    int apiarioId,
    List<int> arniaIds, {
    int days = giorniRecenti,
  }) async {
    await syncPendingControlli();
    final response = await _apiService.get(
        '${ApiConstants.apiariUrl}$apiarioId/controlli/?days=$days&detail=1');
    if (!_isCompleteList(response)) return false;
    final remote = List<Map<String, dynamic>>.from(
        response is List ? response : response['results'] as List);
    // I campi di dettaglio distinguono la risposta completa da quella
    // ridotta di un server non aggiornato, che non va scritta in cache.
    // Una lista vuota e' uguale nei due formati: nessun controllo recente.
    if (remote.isNotEmpty && !remote.first.containsKey('telaini_config')) {
      return false;
    }
    await _controlloDao.replaceArnieFromServer(arniaIds, remote, days: days);
    return true;
  }

  /// Restituisce i controlli di una colonia (prima locale, poi server).
  Future<List<Map<String, dynamic>>> getControlliByColonia(int coloniaId) async {
    List<Map<String, dynamic>> local = await _controlloDao.getByColonia(coloniaId);
    try {
      await syncPendingControlli();
      final response = await _apiService
          .get('${ApiConstants.colonieUrl}$coloniaId/controlli/');
      List<Map<String, dynamic>> remote = [];
      if (response is List) {
        remote = List<Map<String, dynamic>>.from(response);
      } else if (response is Map && response['results'] != null) {
        remote = List<Map<String, dynamic>>.from(response['results']);
      }
      if (_isCompleteList(response)) {
        await _controlloDao.replaceColoniaFromServer(coloniaId, remote);
      } else {
        await _controlloDao.syncFromServer(remote);
      }
      local = await _controlloDao.getByColonia(coloniaId);
    } catch (e) {
      debugPrint('getControlliByColonia error: $e');
    }
    return local;
  }

  /// Vero se [response] contiene l'elenco intero: una lista semplice, o una
  /// pagina senza pagine successive. Solo in quel caso un id assente vuol
  /// dire che il controllo è stato eliminato sul server.
  static bool _isCompleteList(dynamic response) =>
      response is List ||
      (response is Map && response['results'] is List && response['next'] == null);

  /// Elimina un controllo dal server e dal SQLite locale.
  /// Lancia eccezione se la chiamata API fallisce (il record rimane in SQLite).
  /// Un controllo con id negativo esiste solo sul telefono: si elimina solo
  /// dalla cache.
  Future<void> deleteControllo(int id) async {
    id = _idAttuale(id);
    if (id > 0) {
      await _apiService.delete('${ApiConstants.controlliUrl}$id/');
    }
    await _controlloDao.delete(id);
  }

  /// Sync in corso, condivisa da tutte le istanze: due chiamate ravvicinate
  /// (schermata e ritorno della rete) non devono inviare due volte lo stesso
  /// controllo nato offline.
  static Future<int>? _syncInCorso;

  /// Id locale negativo -> id assegnato dal server dopo la sync. Serve a una
  /// schermata aperta prima della sync (form di modifica, elenco) che usa
  /// ancora l'id locale, ormai sparito dalla cache.
  static final Map<int, int> _idDalServer = {};

  static int _idAttuale(int id) => id < 0 ? (_idDalServer[id] ?? id) : id;

  /// Invia al server i controlli creati o modificati offline.
  ///
  /// - id negativo (creato offline): POST, poi la riga locale viene
  ///   sostituita da quella del server con l'id definitivo;
  /// - id positivo (controllo del server modificato offline): PUT su quell'id.
  ///
  /// Se il server risponde con un errore o la rete cade, la riga resta
  /// `pending` e si riprova alla sync successiva. Restituisce quanti controlli
  /// sono stati inviati. Non lancia eccezioni.
  Future<int> syncPendingControlli() {
    return _syncInCorso ??=
        _inviaPendenti().whenComplete(() => _syncInCorso = null);
  }

  Future<int> _inviaPendenti() async {
    try {
      final pendenti = await _controlloDao.getPendingChanges();
      if (pendenti.isEmpty || !await _isOnline()) return 0;

      // Prima le modifiche (id positivi), poi i nuovi nell'ordine in cui sono
      // stati creati: l'id locale e' meno l'ora di creazione (e quelli
      // migrati dalle versioni vecchie sono piu' vicini a zero), quindi
      // l'ordine decrescente e' quello di creazione. Conta per il server, che
      // a parita' di data ordina per id (differenza di peso).
      pendenti.sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));

      var inviati = 0;
      for (final riga in pendenti) {
        final id = riga['id'] as int;
        final payload = payloadPerServer(riga);
        try {
          final response = id < 0
              ? await _apiService.post(ApiConstants.controlliUrl, payload)
              : await _apiService.put(
                  '${ApiConstants.controlliUrl}$id/', payload);
          if (response is Map && response['id'] != null) {
            if (id < 0) _idDalServer[id] = response['id'] as int;
            await _controlloDao.confermaInvio(
              id,
              Map<String, dynamic>.from(response),
              lastUpdatedInviato: riga['last_updated'],
            );
          } else {
            // Senza la riga del server non si puo' aggiornare la cache, ma
            // il controllo non va reinviato: il prossimo aggiornamento porta
            // la versione del server (e la pulizia toglie la riga locale).
            await _controlloDao.markSynced(id);
          }
          inviati++;
        } catch (e) {
          // Resta pending: si riprova alla prossima sync.
          debugPrint('Sync controllo $id non riuscita, resta in attesa: $e');
        }
      }
      return inviati;
    } catch (e) {
      debugPrint('Errore generale durante la sincronizzazione: $e');
      return 0;
    }
  }

  /// Campi che il form invia al server (POST e PUT /controlli/).
  static const _campiServer = [
    'arnia', 'data', 'telaini_scorte', 'telaini_covata', 'presenza_regina',
    'regina_vista', 'uova_fresche', 'celle_reali', 'numero_celle_reali',
    'regina_sostituita', 'sciamatura', 'data_sciamatura', 'note_sciamatura',
    'problemi_sanitari', 'note_problemi', 'note', 'telaini_config',
  ];

  /// Corpo della richiesta per una riga della cache: solo i campi del form,
  /// senza quelli locali (id, sync_status, last_updated) o calcolati dal
  /// server (utente, apiario_nome, peso_differenza_kg, ...). I campi vuoti
  /// si omettono, come fa il form, tranne il peso: null lo cancella.
  @visibleForTesting
  static Map<String, dynamic> payloadPerServer(Map<String, dynamic> riga) {
    final p = <String, dynamic>{};
    for (final campo in _campiServer) {
      final v = riga[campo];
      if (v != null) p[campo] = v;
    }
    final colonia = riga['colonia'] ?? riga['colonia_id'];
    if (colonia != null) p['colonia'] = colonia;
    p['peso_kg'] = riga['peso_kg'];
    return p;
  }
}