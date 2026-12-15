import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'dart:async';
import 'dart:convert';
import 'package:provider/provider.dart';
import '../../constants/theme_constants.dart';
import '../../services/api_service.dart';
import '../../constants/api_constants.dart';
import '../../utils/validators.dart';
import '../../utils/telaini_utils.dart';
import '../../utils/peso_arnia.dart';
import '../../services/controllo_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../../database/database_helper.dart';
import '../../services/notification_service.dart';
import '../../services/storage_service.dart';
import '../../services/regina_service.dart';
import '../../services/language_service.dart';
import '../../l10n/app_strings.dart';
import '../../widgets/contextual_hint.dart';
import '../../widgets/field_help_icon.dart';
import '../../widgets/beehive_illustrations.dart';

class ControlloArniaScreen extends StatefulWidget {
  final int arniaId;
  final int? coloniaId;
  final Map<String, dynamic>? controlloEsistente; // Null se è creazione, altrimenti è modifica

  ControlloArniaScreen({required this.arniaId, this.coloniaId, this.controlloEsistente});
  
  @override
  _ControlloArniaScreenState createState() => _ControlloArniaScreenState();
}

class _ControlloArniaScreenState extends State<ControlloArniaScreen> {
  final _formKey = GlobalKey<FormState>();
  
  // Controllori di testo
  final _dataController = TextEditingController();
  final _noteController = TextEditingController();
  final _noteSciamauturaController = TextEditingController();
  final _noteProblemiController = TextEditingController();
  final _numeroCelleRealiController = TextEditingController();
  final _pesoController = TextEditingController();

  // Valori del form
  DateTime _selectedDate = DateTime.now();
  // stato regina: 'assente' | 'presente' | 'vista'
  String _statoRegina = 'presente';
  bool _uovaFresche = false;
  bool _celleReali = false;
  bool _reginaSostituita = false;
  bool _reginaColorata = false;
  String? _coloreRegina;
  bool _sciamatura = false;
  bool _problemiSanitari = false;
  List<String> _telainiConfig = List.filled(10, 'vuoto');
  String _currentTool = 'covata';
  int _telainiScorte = 0;
  int _telainiCovata = 0;
  int _telainiDiaframma = 0;
  int _tealiniFoglioCereo = 0;
  int _telainiTrappolaVarroa = 0;
  int _telainiGabbiaRegina = 0;
  
  // Stato
  bool _isLoading = false;
  bool _isOnline = true;
  String _errorMessage = '';
  Map<String, dynamic>? _arnia;
  Map<String, dynamic>? _apiario;
  late ControlloService _controlloService;
  StreamSubscription<ConnectivityResult>? _connectivitySub;

  AppStrings get _s => Provider.of<LanguageService>(context, listen: false).strings;

  // Ultimo controllo (solo in modalità creazione)
  Map<String, dynamic>? _lastControllo;
  bool _lastControlloExpanded = false;
  
  @override
  void initState() {
    super.initState();
    _checkConnectivity();
    _loadArnia();
    
    // Imposta la data di oggi come default
    _dataController.text = DateFormat('yyyy-MM-dd').format(_selectedDate);
    
    // Se è un controllo esistente, popola i campi
    if (widget.controlloEsistente != null) {
      _populateFormWithExistingData();
    } else {
      // Valori di default per nuova creazione
      _numeroCelleRealiController.text = '0';
    }
  }
  
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Inizializza i servizi
    final apiService = Provider.of<ApiService>(context, listen: false);
    _controlloService = ControlloService(apiService);
    // Carica il controllo immediatamente precedente (serve sia in creazione,
    // per pre-popolare i telaini, sia in edit, per la deduzione della regina
    // sospetta assente).
    _loadLastControllo();
  }

  Future<void> _loadLastControllo() async {
    try {
      final controlli = await _controlloService.getControlliByArnia(widget.arniaId);
      if (!mounted || controlli.isEmpty) return;
      controlli.sort((a, b) => (b['data'] ?? '').compareTo(a['data'] ?? ''));

      // In edit mode, "ultimo controllo" = quello immediatamente precedente
      // (per data) a quello che sto modificando — non il più recente in
      // assoluto: serve a far funzionare la deduzione della regina sospetta
      // assente anche quando si edita un controllo nel mezzo della cronologia.
      Map<String, dynamic>? prev;
      if (widget.controlloEsistente == null) {
        prev = controlli.first;
      } else {
        final currentId = widget.controlloEsistente!['id'];
        final String currentData = (widget.controlloEsistente!['data'] ?? '').toString();
        for (final c in controlli) {
          if (c['id'] == currentId) continue;
          final String cData = (c['data'] ?? '').toString();
          // controlli è in ordine decrescente per data: il primo con data
          // strettamente minore di quella corrente è il precedente.
          if (cData.compareTo(currentData) < 0) { prev = c; break; }
        }
      }
      if (prev == null) return;

      if (!mounted) return;
      setState(() {
        _lastControllo = prev;
        // Pre-popola i telaini solo in creazione: in edit i campi sono già
        // popolati dal controllo esistente.
        if (widget.controlloEsistente == null) {
          final raw = prev?['telaini_config'];
          if (raw != null && raw.toString().isNotEmpty) {
            try {
              final List<dynamic> config = json.decode(raw.toString());
              // Rispetta la disposizione salvata nell'ultimo controllo:
              // niente riordino automatico (c'è il pulsante "Auto ordina").
              _telainiConfig = normalizeTelaini(List<String>.from(config));
              _updateTelainiCounters();
            } catch (_) {}
          }
        }
      });
    } catch (e) {
      debugPrint('ControlloArniaScreen: impossibile caricare l\'ultimo controllo – $e');
    }
  }
  
  Future<void> _checkConnectivity() async {
    var connectivityResult = await Connectivity().checkConnectivity();
    if (!mounted) return;
    setState(() {
      _isOnline = connectivityResult != ConnectivityResult.none;
    });

    // Ascolta i cambiamenti di connettività (annullato in dispose)
    _connectivitySub = Connectivity().onConnectivityChanged.listen((result) {
      if (!mounted) return;
      setState(() {
        _isOnline = result != ConnectivityResult.none;
      });

      // Se torniamo online, invia i controlli salvati offline
      if (_isOnline) {
        _controlloService.syncPendingControlli().then((inviati) {
          if (inviati > 0 && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(_s.controlloFormSyncOk)),
            );
          }
        });
      }
    });
  }
  
  void _populateFormWithExistingData() {
    final controllo = widget.controlloEsistente!;
    
    _dataController.text = controllo['data'];
    _noteController.text = controllo['note'] ?? '';
    _pesoController.text = PesoArnia.perCampo(
      controllo['peso_kg'],
      separatore: _s.locale.languageCode == 'it' ? ',' : '.',
    );
    final presenzaRegina = controllo['presenza_regina'] ?? true;
    final reginaVista = controllo['regina_vista'] ?? false;
    _statoRegina = !presenzaRegina ? 'assente' : (reginaVista ? 'vista' : 'presente');
    _uovaFresche = controllo['uova_fresche'];
    _celleReali = controllo['celle_reali'];
    _numeroCelleRealiController.text = controllo['numero_celle_reali'].toString();
    _reginaSostituita = controllo['regina_sostituita'];
    _sciamatura = controllo['sciamatura'];
    _problemiSanitari = controllo['problemi_sanitari'];
    
    if (controllo['sciamatura']) {
      _noteSciamauturaController.text = controllo['note_sciamatura'] ?? '';
    }
    
    if (controllo['problemi_sanitari']) {
      _noteProblemiController.text = controllo['note_problemi'] ?? '';
    }
    
    // Carica configurazione dei telaini se disponibile
    if (controllo['telaini_config'] != null && controllo['telaini_config'].isNotEmpty) {
      try {
        final List<dynamic> config = json.decode(controllo['telaini_config']);
        // In edit la disposizione salvata dall'utente va mostrata com'è.
        _telainiConfig = normalizeTelaini(List<String>.from(config));
      } catch (e) {
        debugPrint('Errore nel parsing della configurazione telaini: $e');
      }
    } else {
      // Distribuzione di default basata sui valori di telaini_scorte e telaini_covata
      _telainiScorte = controllo['telaini_scorte'];
      _telainiCovata = controllo['telaini_covata'];
      _distribuisciTelaini();
    }
    
    _updateTelainiCounters(); // Aggiorna i contatori basati sulla configurazione
  }
  
  void _scheduleControlloNotifications() {
    final int arniaId = widget.arniaId;
    final int arniaNumero = (_arnia?['numero'] as int?) ?? arniaId;
    final String apiarioNome = (_apiario?['nome'] as String?) ?? '';
    final notif = NotificationService();

    // Verifica orfanità: celle reali visibili + assenza regina
    if (_celleReali && _statoRegina == 'assente') {
      notif.scheduleOrfanitaReminders(
        arniaId: arniaId,
        arniaNumero: arniaNumero,
        apiarioNome: apiarioNome,
        dataControllo: _selectedDate,
      );
    }

    // Rischio sciamatura: celle reali o sciamatura già avvenuta
    if (_celleReali || _sciamatura) {
      notif.scheduleSciamaturaReminders(
        arniaId: arniaId,
        arniaNumero: arniaNumero,
        apiarioNome: apiarioNome,
        dataControllo: _selectedDate,
      );
    }
  }

  void _distribuisciTelaini() {
    // Costruisce la lista flat e applica l'ordinamento canonico:
    // scorte(sx) | covata(sx) | foglio_cereo | covata(dx) | scorte(dx) | nutritore | diaframma | vuoto
    final raw = <String>[
      for (int i = 0; i < _telainiScorte; i++) 'scorte',
      for (int i = 0; i < _telainiCovata; i++) 'covata',
    ];
    while (raw.length < 10) raw.add('vuoto');
    _telainiConfig = sortTelaini(raw.sublist(0, 10));
  }
  
  Future<void> _loadArnia() async {
    setState(() {
      _isLoading = true;
    });
    
    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      
      // Carica l'arnia
      if (_isOnline) {
        try {
          final response = await apiService.get('${ApiConstants.arnieUrl}${widget.arniaId}/');
          setState(() {
            _arnia = response;
          });
          
          // Carica l'apiario
          if (_arnia != null) {
            final apiarioResponse = await apiService.get('${ApiConstants.apiariUrl}${_arnia!['apiario']}/');
            setState(() {
              _apiario = apiarioResponse;
            });
          }
        } catch (e) {
          debugPrint('Errore nel caricamento online dell\'arnia: $e');
          _loadArniaOffline();
        }
      } else {
        _loadArniaOffline();
      }
    } catch (e) {
      debugPrint('Errore generale nel caricamento dell\'arnia: $e');
      setState(() {
        _errorMessage = _s.controlloFormErrCaricoArnia;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _loadArniaOffline() async {
    try {
      // Carica l'arnia dal database locale usando DatabaseHelper
      final dbHelper = DatabaseHelper();
      final arnieList = await dbHelper.query(
        dbHelper.tableArnie,
        where: 'id = ?',
        whereArgs: [widget.arniaId],
      );
      
      if (arnieList.isNotEmpty) {
        setState(() {
          _arnia = arnieList.first;
        });
        
        // Carica l'apiario
        if (_arnia != null) {
          final apiariList = await dbHelper.query(
            dbHelper.tableApiari,
            where: 'id = ?',
            whereArgs: [_arnia!['apiario']],
          );
          
          if (apiariList.isNotEmpty) {
            setState(() {
              _apiario = apiariList.first;
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Errore nel caricamento offline dell\'arnia: $e');
    }
  }
  
  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: ThemeConstants.primaryColor,
              onPrimary: Colors.white,
              onSurface: Colors.black,
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: ThemeConstants.primaryColor,
              ),
            ),
          ),
          child: child!,
        );
      },
    );
    
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _dataController.text = DateFormat('yyyy-MM-dd').format(_selectedDate);
      });
    }
  }
  
  void _updateTelainiCounters() {
    int covata = 0;
    int scorte = 0;
    int diaframma = 0;
    int foglioCereo = 0;
    int trappolaVarroa = 0;
    int gabbiaRegina = 0;

    for (String tipo in _telainiConfig) {
      // Un telaino misto conta sia come covata sia come scorte (come sul web).
      if (tipo == 'covata' || tipo == 'misto') covata++;
      if (tipo == 'scorte' || tipo == 'misto') scorte++;
      if (tipo == 'diaframma') diaframma++;
      if (tipo == 'foglio_cereo') foglioCereo++;
      if (tipo == 'trappola_varroa') trappolaVarroa++;
      if (tipo == 'gabbia_regina') gabbiaRegina++;
    }

    setState(() {
      _telainiCovata = covata;
      _telainiScorte = scorte;
      _telainiDiaframma = diaframma;
      _tealiniFoglioCereo = foglioCereo;
      _telainiTrappolaVarroa = trappolaVarroa;
      _telainiGabbiaRegina = gabbiaRegina;
    });
  }
  
  void _applyTool(int position) {
    setState(() {
      _telainiConfig[position] = _currentTool;
      _updateTelainiCounters();
    });
  }
  
  Future<void> _aggiornaColoreRegina() async {
    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      final storageService = Provider.of<StorageService>(context, listen: false);
      final reginaData = await apiService.get('${ApiConstants.arnieUrl}${widget.arniaId}/regina/');
      if (reginaData != null && reginaData['id'] != null) {
        final int reginaId = reginaData['id'];
        await apiService.patch(
          '${ApiConstants.regineUrl}$reginaId/',
          {'colore_marcatura': _coloreRegina, 'marcata': true},
        );
        // Aggiorna cache locale (allineato con _segnalaReginaSospettaAssente)
        final cachedRegine = await storageService.getStoredData('regine');
        final list = List<Map<String, dynamic>>.from(cachedRegine);
        final idx = list.indexWhere((r) => r['id'] == reginaId);
        if (idx >= 0) {
          list[idx]['marcata'] = true;
          list[idx]['colore_marcatura'] = _coloreRegina;
          await storageService.saveData('regine', list);
        }
      }
    } catch (e) {
      debugPrint('Errore aggiornamento colore regina: $e');
    }
  }

  /// Marca/smarca la regina attiva di questa arnia come "sospetta assente".
  /// Idempotente: non fa nulla se lo stato è già quello richiesto.
  Future<void> _segnalaReginaSospettaAssente(bool sospetta) async {
    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      final storageService = Provider.of<StorageService>(context, listen: false);

      final response = await apiService.get('${ApiConstants.arnieUrl}${widget.arniaId}/regina/');
      if (response == null || response['id'] == null) return;

      final int reginaId = response['id'];
      if (response['sospetta_assente'] == sospetta) return;

      await apiService.patch(
        '${ApiConstants.regineUrl}$reginaId/',
        {'sospetta_assente': sospetta},
      );

      final cachedRegine = await storageService.getStoredData('regine');
      final list = List<Map<String, dynamic>>.from(cachedRegine);
      final idx = list.indexWhere((r) => r['id'] == reginaId);
      if (idx >= 0) {
        list[idx]['sospetta_assente'] = sospetta;
        await storageService.saveData('regine', list);
      }

      debugPrint('Regina $reginaId: sospetta_assente=$sospetta');
    } catch (e) {
      debugPrint('Errore deduzione assenza regina: $e');
    }
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) {
      // Il campo peso e' in cima al form, lontano dal pulsante: senza avviso
      // il salvataggio sembrerebbe non fare nulla.
      if (!PesoArnia.valido(_pesoController.text)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_s.controlloFormErrPesoArnia),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });
    
    try {
      // Prepara i dati
      Map<String, dynamic> data = {
        'arnia': widget.arniaId,
        if (widget.coloniaId != null) 'colonia': widget.coloniaId,
        'data': _dataController.text,
        'telaini_scorte': _telainiScorte,
        'telaini_covata': _telainiCovata,
        'presenza_regina': _statoRegina != 'assente',
        'regina_vista': _statoRegina == 'vista',
        'uova_fresche': _uovaFresche,
        'celle_reali': _celleReali,
        'numero_celle_reali': int.parse(_numeroCelleRealiController.text),
        'regina_sostituita': _reginaSostituita,
        'sciamatura': _sciamatura,
        'problemi_sanitari': _problemiSanitari,
        'note': _noteController.text,
        'telaini_config': json.encode(_telainiConfig),
        // Sempre presente: in modifica un campo svuotato deve cancellare il
        // peso salvato (null), non lasciare quello vecchio.
        'peso_kg': PesoArnia.parse(_pesoController.text),
      };
      
      // Aggiungi campi opzionali
      if (_sciamatura && _noteSciamauturaController.text.isNotEmpty) {
        data['note_sciamatura'] = _noteSciamauturaController.text;
      }
      
      if (_problemiSanitari && _noteProblemiController.text.isNotEmpty) {
        data['note_problemi'] = _noteProblemiController.text;
      }
      
      // Crea o aggiorna controllo
      Map<String, dynamic> result;
      final bool isCreazione = widget.controlloEsistente == null;
      if (isCreazione) {
        result = await _controlloService.saveControllo(data);
        _scheduleControlloNotifications();
      } else {
        final int controlloId = widget.controlloEsistente!['id'];
        result = await _controlloService.updateControllo(controlloId, data);
      }

      // ── Effetti collaterali: si applicano sia in creazione sia in edit ──

      // Auto-crea scheda regina base se segnalata e non ancora presente.
      // Deve precedere _aggiornaColoreRegina: se la regina non esiste ancora,
      // la PATCH fallirebbe silenziosamente e il colore andrebbe perso.
      if (_statoRegina != 'assente' && _isOnline) {
        final apiService = Provider.of<ApiService>(context, listen: false);
        final storageService = Provider.of<StorageService>(context, listen: false);
        final reginaCreata = await ReginaService.maybeAutoCreate(
          arniaId: widget.arniaId,
          coloniaId: widget.coloniaId,
          presenzaRegina: true,
          dataControllo: _dataController.text,
          apiService: apiService,
          storageService: storageService,
        );
        if (reginaCreata != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_s.controlloFormReginaAutoCreata),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }

      // Aggiorna colore regina se richiesto (dopo maybeAutoCreate, così la
      // regina è garantita esistente prima della PATCH).
      if (_reginaColorata && _coloreRegina != null && _isOnline) {
        await _aggiornaColoreRegina();
      }

      // Deduzione "regina sospetta assente": 2 controlli consecutivi senza
      // regina e senza uova fresche → marca la regina come sospetta. Se in
      // questo controllo la regina riappare in qualsiasi forma (vista,
      // dichiarata presente o uova fresche), il flag viene rimosso. Eseguito
      // anche su edit per restare coerente con i dati.
      if (_isOnline) {
        if (_statoRegina == 'assente' && !_uovaFresche) {
          if (_lastControllo != null) {
            final bool prevAssente = !(_lastControllo!['presenza_regina'] ?? true);
            final bool prevNoUova = !(_lastControllo!['uova_fresche'] ?? false);
            if (prevAssente && prevNoUova) {
              await _segnalaReginaSospettaAssente(true);
            }
          }
        } else {
          // _statoRegina è 'vista' o 'presente', oppure uova_fresche=true:
          // in tutti questi casi consideriamo la regina presente e ripuliamo
          // un eventuale flag impostato in precedenza.
          await _segnalaReginaSospettaAssente(false);
        }
      }

      if (mounted) {
        final msg = isCreazione
            ? (_isOnline ? _s.controlloFormSavedOk : _s.controlloFormSavedOffline)
            : (_isOnline ? _s.controlloFormUpdatedOk : _s.controlloFormUpdatedOffline);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: _isOnline ? Colors.green : Colors.orange,
          ),
        );
      }

      Navigator.of(context).pop(result);

    } catch (e) {
      debugPrint('Errore nel salvataggio del controllo: $e');
      setState(() {
        _errorMessage = _s.controlloFormErrGeneric;
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }
  
  @override
  Widget build(BuildContext context) {
    Provider.of<LanguageService>(context);
    final s = _s;
    if (_isLoading && _arnia == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(s.controlloFormTitleLoading),
        ),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final Color arniaColor = _arnia != null
        ? Color(int.parse(_arnia!['colore_hex'].replaceAll('#', '0xFF')))
        : Colors.brown;
    final Color fgColor = arniaColor.computeLuminance() > 0.5 ? Colors.black : Colors.white;

    final bool isNucleo = (_arnia?['tipo_arnia'] as String?) == 'nucleo';
    final int arniaNumero = _arnia?['numero'] as int? ?? widget.arniaId;
    final String arniaLabel = _arnia != null
        ? (isNucleo ? s.controlloFormNucleoLabel(arniaNumero) : s.controlloFormArniaLabel(arniaNumero))
        : s.controlloFormArniaLabel(widget.arniaId);
    final String actionLabel = widget.controlloEsistente == null ? s.controlloFormTitleNew : s.controlloFormTitleEdit;

    return Scaffold(
      appBar: AppBar(
        title: Text('$actionLabel – $arniaLabel'),
        backgroundColor: arniaColor,
        foregroundColor: fgColor,
        actions: [
          // Indicatore connettività
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: Icon(
              _isOnline ? Icons.wifi : Icons.wifi_off,
              color: _isOnline ? fgColor : Colors.orange,
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ContextualHint(
                prefKey: 'controllo_form_v1',
                message: _s.controlloFormIntroHint,
              ),
              // Banner modalità offline
              if (!_isOnline)
                Container(
                  padding: EdgeInsets.all(12),
                  margin: EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.wifi_off, color: Colors.orange),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.controlloFormOfflineMsg,
                          style: TextStyle(color: Colors.orange[800]),
                        ),
                      ),
                    ],
                  ),
                ),
              
              // Messaggio di errore
              if (_errorMessage.isNotEmpty)
                Container(
                  padding: EdgeInsets.all(12),
                  margin: EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: Colors.red),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage,
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ),
              
              // Informazioni Arnia
              if (_arnia != null)
                Card(
                  color: arniaColor.withOpacity(0.1),
                  margin: EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: arniaColor,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Text(
                              _arnia!['numero'].toString(),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: arniaColor.computeLuminance() > 0.5 ? Colors.black : Colors.white,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.controlloFormArniaLabel(_arnia!['numero'] as int),
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_apiario != null)
                                Text(
                                  _apiario!['nome'],
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: Colors.grey[700],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              
              // Riepilogo ultimo controllo (solo in creazione)
              _buildLastControlloCard(),

              // Sezione Data
              Card(
                margin: EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.controlloFormSectionData,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      GestureDetector(
                        onTap: () => _selectDate(context),
                        child: AbsorbPointer(
                          child: TextFormField(
                            controller: _dataController,
                            decoration: InputDecoration(
                              labelText: s.controlloFormLblData,
                              prefixIcon: Icon(Icons.calendar_today),
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                            ),
                            validator: (value) => Validators.required(value),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('controllo_peso_kg'),
                        controller: _pesoController,
                        decoration: InputDecoration(
                          labelText: s.controlloFormLblPesoArnia,
                          helperText: s.controlloFormHelperPesoArnia,
                          prefixIcon: const Icon(Icons.scale),
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) =>
                            PesoArnia.valido(value) ? null : s.controlloFormErrPesoArnia,
                      ),
                    ],
                  ),
                ),
              ),
              
              // Configuratore Telaini
              Card(
                margin: EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.controlloFormSectionTelaini,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      
                      // Strumenti di selezione
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildToolButton('covata', s.controlloFormTelainiCovata, Colors.red, Icons.grid_4x4),
                          _buildToolButton('scorte', s.controlloFormTelainiScorte, Colors.amber, Icons.grid_4x4),
                          _buildToolButton('misto', s.controlloFormTelainiMisto, Colors.deepOrange, Icons.view_agenda),
                          _buildToolButton('foglio_cereo', s.controlloFormTelainiFoglioCereo, Colors.yellow.shade200, Icons.description),
                          _buildToolButton('diaframma', s.controlloFormTelainiDiaframma, Colors.black, Icons.vertical_split),
                          _buildToolButton('nutritore', s.controlloFormTelainiNutritore, const Color(0xFFE8D4B9), Icons.coffee),
                          _buildToolButton('trappola_varroa', s.controlloFormTelainiTrappolaVarroa, const Color(0xFF6D4C41), Icons.bug_report),
                          _buildToolButton('gabbia_regina', s.controlloFormTelainiGabbiaRegina, const Color(0xFF7E57C2), Icons.lock_outline),
                          _buildToolButton('vuoto', s.controlloFormTelainiVuoto, Colors.grey.shade300, Icons.clear),
                        ],
                      ),
                      
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          icon: const Icon(Icons.sort, size: 16),
                          label: Text(s.controlloFormAutoOrdina, style: const TextStyle(fontSize: 13)),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.green.shade700,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          ),
                          onPressed: () => setState(() {
                            _telainiConfig = sortTelaini(_telainiConfig);
                            _updateTelainiCounters();
                          }),
                        ),
                      ),
                      if (widget.controlloEsistente == null && _lastControllo != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Icon(Icons.history, size: 13, color: Colors.blue.shade600),
                              const SizedBox(width: 4),
                              Text(
                                s.controlloFormPreCaricato,
                                style: TextStyle(fontSize: 12, color: Colors.blue.shade600),
                              ),
                            ],
                          ),
                        ),
                      Text(s.controlloFormToccaTelaino, style: const TextStyle(color: Colors.grey)),
                      const SizedBox(height: 8),
                      
                      // Visualizzazione Arnia
                      Container(
                        padding: EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          border: Border.all(color: Colors.brown, width: 2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(10, (index) {
                            return _buildTelainoItem(index);
                          }),
                        ),
                      ),
                      
                      const SizedBox(height: 16),
                      
                      // Contatori
                      Wrap(
                        alignment: WrapAlignment.spaceAround,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildCounter(s.controlloFormTelainiCovata, _telainiCovata, Colors.red),
                          _buildCounter(s.controlloFormTelainiScorte, _telainiScorte, Colors.amber),
                          if (_telainiDiaframma > 0) _buildCounter(s.controlloFormTelainiDiaframma, _telainiDiaframma, Colors.blueGrey),
                          if (_tealiniFoglioCereo > 0) _buildCounter(s.controlloFormTelainiFoglioCereo, _tealiniFoglioCereo, Colors.yellow.shade600),
                          if (_telainiTrappolaVarroa > 0) _buildCounter(s.controlloFormTelainiTrappolaVarroa, _telainiTrappolaVarroa, const Color(0xFF6D4C41)),
                          if (_telainiGabbiaRegina > 0) _buildCounter(s.controlloFormTelainiGabbiaRegina, _telainiGabbiaRegina, const Color(0xFF7E57C2)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              
              // Sezione Regina
              Card(
                margin: EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.controlloFormSectionRegina,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 16),

                      // Stato regina: selezione unica a 3 stati
                      Row(
                        children: [
                          HandDrawnQueenBee(size: 22, color: ThemeConstants.primaryColor),
                          SizedBox(width: 12),
                          Text(s.controlloFormLblStatoRegina, style: const TextStyle(fontSize: 15)),
                          FieldHelpIcon('Seleziona "Sì" se hai visto la regina, "Indiretto" se vedi uova fresche (< 3 giorni), "No" se non ci sono segni di covata fresca.'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _buildStatoReginaButton('assente', s.controlloFormReginaAssente, Colors.red.shade400)),
                          SizedBox(width: 6),
                          Expanded(child: _buildStatoReginaButton('presente', s.controlloFormReginaPresente, Colors.orange)),
                          SizedBox(width: 6),
                          Expanded(child: _buildStatoReginaButton('vista', s.controlloFormReginaVista, Colors.green)),
                        ],
                      ),
                      const SizedBox(height: 4),

                      if (_statoRegina != 'assente') ...[
                        _buildSwitchTile(
                          s.controlloFormUovaFresche,
                          s.controlloFormUovaFrescheDesc,
                          Icons.egg_alt,
                          _uovaFresche,
                          (value) => setState(() => _uovaFresche = value),
                        ),
                      ],

                      _buildSwitchTile(
                        s.controlloFormCelleReali,
                        s.controlloFormCelleRealiDesc,
                        Icons.change_history,
                        _celleReali,
                        (value) {
                          setState(() {
                            _celleReali = value;
                            if (!value) _numeroCelleRealiController.text = '0';
                          });
                        },
                      ),

                      if (_celleReali)
                        Padding(
                          padding: EdgeInsets.only(left: 48, right: 16, top: 8, bottom: 8),
                          child: TextFormField(
                            controller: _numeroCelleRealiController,
                            decoration: InputDecoration(
                              labelText: s.controlloFormLblNumeroCelleReali,
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                            ),
                            keyboardType: TextInputType.number,
                            validator: (value) => Validators.positiveInteger(value),
                          ),
                        ),

                      _buildSwitchTile(
                        s.controlloFormReginaSostituita,
                        s.controlloFormReginaSostituitaDesc,
                        Icons.swap_horiz,
                        _reginaSostituita,
                        (value) => setState(() => _reginaSostituita = value),
                      ),

                      // Colorazione regina
                      _buildSwitchTile(
                        s.controlloFormReginaColorata,
                        s.controlloFormReginaColorataDesc,
                        Icons.palette,
                        _reginaColorata,
                        (value) => setState(() {
                          _reginaColorata = value;
                          if (!value) _coloreRegina = null;
                        }),
                      ),

                      if (_reginaColorata) ...[
                        Padding(
                          padding: EdgeInsets.only(left: 16, top: 8, bottom: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.controlloFormColoreRegina, style: TextStyle(color: Colors.grey[700])),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.start,
                                children: [
                                  _buildColorButton('bianco', Colors.white),
                                  _buildColorButton('giallo', Colors.yellow),
                                  _buildColorButton('rosso', Colors.red),
                                  _buildColorButton('verde', Colors.green),
                                  _buildColorButton('blu', Colors.blue),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              
              // Sezione Sciamatura
              Card(
                margin: EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.controlloFormSectionSciamatura,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),

                      _buildSwitchTile(
                        s.controlloFormSciamatura,
                        s.controlloFormSciamaturaCodice,
                        Icons.grain,
                        _sciamatura,
                        (value) => setState(() => _sciamatura = value),
                      ),

                      if (_sciamatura)
                        Padding(
                          padding: EdgeInsets.only(left: 48, right: 16, top: 8, bottom: 8),
                          child: TextFormField(
                            controller: _noteSciamauturaController,
                            decoration: InputDecoration(
                              labelText: s.controlloFormNoteSciamatura,
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                            ),
                            maxLines: 3,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              
              // Sezione Problemi Sanitari
              Card(
                margin: EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.controlloFormSectionProblemi,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),

                      _buildSwitchTile(
                        s.controlloFormProblemi,
                        s.controlloFormProblemiDesc,
                        Icons.healing,
                        _problemiSanitari,
                        (value) => setState(() => _problemiSanitari = value),
                      ),

                      if (_problemiSanitari)
                        Padding(
                          padding: EdgeInsets.only(left: 48, right: 16, top: 8, bottom: 8),
                          child: TextFormField(
                            controller: _noteProblemiController,
                            decoration: InputDecoration(
                              labelText: s.controlloFormDettagliProblemi,
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                            ),
                            maxLines: 3,
                            validator: (value) {
                              if (_problemiSanitari && (value == null || value.isEmpty)) {
                                return s.controlloFormValidateProblemi;
                              }
                              return null;
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              
              // Sezione Note
              Card(
                margin: EdgeInsets.only(bottom: 24),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.controlloFormSectionNote,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _noteController,
                        decoration: InputDecoration(
                          labelText: s.controlloFormLblNote,
                          hintText: s.controlloFormHintNote,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                        ),
                        maxLines: 5,
                      ),
                    ],
                  ),
                ),
              ),
              
              // Pulsanti
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          s.dialogCancelBtn,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: ThemeConstants.primaryColor),
                      ),
                    ),
                  ),
                  SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _submitForm,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: _isLoading
                            ? SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : Text(
                                widget.controlloEsistente == null ? s.controlloFormBtnSalva : s.controlloFormBtnAggiorna,
                                style: const TextStyle(fontSize: 16),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
  
  // ---------------------------------------------------------------------------
  // Riepilogo ultimo controllo
  // ---------------------------------------------------------------------------

  Widget _buildLastControlloCard() {
    if (widget.controlloEsistente != null || _lastControllo == null) {
      return const SizedBox.shrink();
    }
    final lc = _lastControllo!;
    final data = lc['data'] as String? ?? '—';
    final presenzaRegina = lc['presenza_regina'] ?? true;
    final reginaVista = lc['regina_vista'] ?? false;
    final String statoRegina = !(presenzaRegina as bool)
        ? _s.controlloFormReginaAssente
        : ((reginaVista as bool) ? _s.controlloFormReginaVista : _s.controlloFormReginaPresente);
    final Color statoReginaColor = !presenzaRegina
        ? Colors.red
        : (reginaVista ? Colors.amber.shade700 : Colors.orange);
    final celleReali = (lc['celle_reali'] as bool?) ?? false;
    final sciamatura = (lc['sciamatura'] as bool?) ?? false;
    final problemiSanitari = (lc['problemi_sanitari'] as bool?) ?? false;
    final note = (lc['note'] as String?)?.isNotEmpty == true ? lc['note'] as String : null;
    final peso = PesoArnia.perVisualizzazione(
      lc['peso_kg'],
      lc['peso_differenza_kg'],
      separatore: _s.controlloPesoSeparatoreDecimale,
    );

    // Conta tipi dalla config
    List<String> prevConfig = List.filled(10, 'vuoto');
    final rawConfig = lc['telaini_config'];
    if (rawConfig != null && rawConfig.toString().isNotEmpty) {
      try {
        prevConfig = List<String>.from(json.decode(rawConfig.toString()) as List);
      } catch (_) {}
    }
    final int prevCovata  = prevConfig.where((t) => t == 'covata' || t == 'misto').length;
    final int prevScorte  = prevConfig.where((t) => t == 'scorte' || t == 'misto').length;
    final int prevDiaframma = prevConfig.where((t) => t == 'diaframma').length;
    final int prevFoglioCereo = prevConfig.where((t) => t == 'foglio_cereo').length;
    final int prevTrappolaVarroa = prevConfig.where((t) => t == 'trappola_varroa').length;
    final int prevGabbiaRegina = prevConfig.where((t) => t == 'gabbia_regina').length;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: Colors.blue.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Colors.blue.shade200),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _lastControlloExpanded = !_lastControlloExpanded),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header sempre visibile
              Row(
                children: [
                  Icon(Icons.history, size: 18, color: Colors.blue.shade700),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _s.controlloFormLastControllo(data),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.blue.shade800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Icon(
                    _lastControlloExpanded
                        ? Icons.expand_less
                        : Icons.expand_more,
                    color: Colors.blue.shade600,
                    size: 20,
                  ),
                ],
              ),
              // Mini telaini preview (sempre visibile)
              const SizedBox(height: 8),
              _buildMiniTelainiPreview(prevConfig),

              // Dettagli espandibili
              if (_lastControlloExpanded) ...[
                const SizedBox(height: 10),
                const Divider(height: 1),
                const SizedBox(height: 10),
                // Telaini counts
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (prevCovata > 0) _buildMiniChip(_s.controlloFormCovataCount(prevCovata), Colors.red),
                    if (prevScorte > 0) _buildMiniChip(_s.controlloFormScorteCount(prevScorte), Colors.amber.shade700),
                    if (prevDiaframma > 0) _buildMiniChip(_s.controlloFormDiaframmaCount(prevDiaframma), Colors.blueGrey),
                    if (prevFoglioCereo > 0) _buildMiniChip(_s.controlloFormFoglioCereoCount(prevFoglioCereo), Colors.yellow.shade700),
                    if (prevTrappolaVarroa > 0) _buildMiniChip(_s.controlloFormTrappolaVarroaCount(prevTrappolaVarroa), const Color(0xFF6D4C41)),
                    if (prevGabbiaRegina > 0) _buildMiniChip(_s.controlloFormGabbiaReginaCount(prevGabbiaRegina), const Color(0xFF7E57C2)),
                    if (peso != null) _buildMiniChip(peso, Colors.brown),
                  ],
                ),
                const SizedBox(height: 8),
                // Regina
                Row(
                  children: [
                    HandDrawnQueenBee(size: 14, color: statoReginaColor),
                    const SizedBox(width: 4),
                    Text(
                      _s.controlloFormReginaLabel(statoRegina),
                      style: TextStyle(fontSize: 12, color: statoReginaColor, fontWeight: FontWeight.w600),
                    ),
                    if (celleReali) ...[
                      const SizedBox(width: 12),
                      Icon(Icons.change_history, size: 14, color: Colors.orange.shade700),
                      const SizedBox(width: 4),
                      Text(
                        _s.controlloFormCelleReali,
                        style: TextStyle(fontSize: 12, color: Colors.orange.shade700),
                      ),
                    ],
                  ],
                ),
                // Alert sanitari
                if (sciamatura || problemiSanitari) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (sciamatura) ...[
                        Icon(Icons.grain, size: 14, color: Colors.red.shade600),
                        const SizedBox(width: 4),
                        Text(
                          _s.controlloFormSectionSciamatura,
                          style: TextStyle(fontSize: 12, color: Colors.red.shade600),
                        ),
                        const SizedBox(width: 12),
                      ],
                      if (problemiSanitari) ...[
                        Icon(Icons.healing, size: 14, color: Colors.purple.shade600),
                        const SizedBox(width: 4),
                        Text(
                          _s.controlloFormSectionProblemi,
                          style: TextStyle(fontSize: 12, color: Colors.purple.shade600),
                        ),
                      ],
                    ],
                  ),
                ],
                // Note
                if (note != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.notes, size: 14, color: Colors.grey.shade600),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          note,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontStyle: FontStyle.italic),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Telaino misto: metà covata (rosso) e metà scorte (ambra).
  static const LinearGradient _mistoGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0.5, 0.5],
    colors: [Colors.red, Colors.amber],
  );

  Widget _buildMiniTelainiPreview(List<String> config) {
    Color _colorForTipo(String tipo) {
      switch (tipo) {
        case 'covata':          return Colors.red;
        case 'scorte':          return Colors.amber;
        case 'diaframma':       return Colors.black54;
        case 'foglio_cereo':    return Colors.yellow.shade300;
        case 'nutritore':       return const Color(0xFFE8D4B9);
        case 'trappola_varroa': return const Color(0xFF6D4C41);
        case 'gabbia_regina':   return const Color(0xFF7E57C2);
        default:                return Colors.grey.shade300;
      }
    }

    return SizedBox(
      height: 32,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(config.length, (i) {
          final tipo = config[i];
          final isDiaframma = tipo == 'diaframma';
          return Container(
            width: isDiaframma ? 5 : 16,
            height: 32,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: tipo == 'misto' ? null : _colorForTipo(tipo),
              gradient: tipo == 'misto' ? _mistoGradient : null,
              borderRadius: BorderRadius.circular(2),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildMiniChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildToolButton(String tool, String label, Color color, IconData icon) {
    final isSelected = _currentTool == tool;
    
    return GestureDetector(
      onTap: () {
        setState(() {
          _currentTool = tool;
        });
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? color : color.withOpacity(0.2),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? color.withOpacity(0.8) : color.withOpacity(0.4),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: isSelected ? (color.computeLuminance() > 0.5 ? Colors.black : Colors.white) : color,
              size: 32,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? (color.computeLuminance() > 0.5 ? Colors.black : Colors.white) : Colors.black87,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildTelainoItem(int position) {
    final tipo = _telainiConfig[position];
    Color color;
    double width;
    IconData icon;
    Gradient? gradient;

    switch (tipo) {
      case 'covata':
        color = Colors.red;
        width = 24;
        icon = Icons.grid_4x4;
        break;
      case 'scorte':
        color = Colors.amber;
        width = 24;
        icon = Icons.grid_4x4;
        break;
      case 'misto':
        color = Colors.deepOrange;
        width = 24;
        icon = Icons.view_agenda;
        gradient = _mistoGradient;
        break;
      case 'diaframma':
        color = Colors.black;
        width = 10;
        icon = Icons.vertical_split;
        break;
      case 'foglio_cereo':
        color = Colors.yellow.shade200;
        width = 24;
        icon = Icons.description;
        break;
      case 'nutritore':
        color = Color(0xFFE8D4B9);
        width = 24;
        icon = Icons.coffee;
        break;
      case 'trappola_varroa':
        color = const Color(0xFF6D4C41);
        width = 24;
        icon = Icons.bug_report;
        gradient = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.32, 0.36, 0.64, 0.68, 1.0],
          colors: [
            Color(0xFF6D4C41), Color(0xFF6D4C41),
            Color(0xFF3E2723), Color(0xFF3E2723),
            Color(0xFF6D4C41), Color(0xFF6D4C41),
          ],
        );
        break;
      case 'gabbia_regina':
        color = const Color(0xFF7E57C2);
        width = 24;
        icon = Icons.lock_outline;
        gradient = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFB39DDB), Color(0xFF7E57C2), Color(0xFF5E35B1)],
        );
        break;
      case 'vuoto':
      default:
        color = Colors.grey.shade300;
        width = 24;
        icon = Icons.clear;
    }

    return GestureDetector(
      onTap: () {
        _applyTool(position);
      },
      child: Container(
        width: width,
        height: 100,
        margin: EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: gradient == null ? color : null,
          gradient: gradient,
          border: Border.all(
            color: color.withOpacity(0.8),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top icon (very small)
            Icon(
              icon,
              size: 8,
              color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white,
            ),

            // Number at bottom
            Container(
              width: double.infinity,
              alignment: Alignment.center,
              padding: EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(1),
                  bottomRight: Radius.circular(1),
                ),
              ),
              child: Text(
                '${position + 1}',
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildCounter(String label, int value, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              color: color.computeLuminance() > 0.5 ? Colors.black : color,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value.toString(),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color.computeLuminance() > 0.5 ? Colors.black : color,
            ),
          ),
        ],
      ),
    );
  }
  
  Widget _buildStatoReginaButton(String stato, String label, Color color) {
    final isSelected = _statoRegina == stato;
    return GestureDetector(
      onTap: () => setState(() {
        _statoRegina = stato;
        if (stato == 'assente') _uovaFresche = false;
      }),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.85) : color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? color : color.withOpacity(0.4),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HandDrawnQueenBee(size: 22, color: isSelected ? Colors.white : color),
            SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? Colors.white : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _coloreLegenda(String colore) {
    switch (colore) {
      case 'bianco': return '1, 6';
      case 'giallo': return '2, 7';
      case 'rosso':  return '3, 8';
      case 'verde':  return '4, 9';
      case 'blu':    return '5, 0';
      default:       return '';
    }
  }

  Widget _buildColorButton(String colore, Color color) {
    final isSelected = _coloreRegina == colore;
    return GestureDetector(
      onTap: () => setState(() => _coloreRegina = colore),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? Colors.black : Colors.grey.shade400,
                  width: isSelected ? 3 : 1,
                ),
                boxShadow: isSelected
                    ? [BoxShadow(color: Colors.black26, blurRadius: 4, spreadRadius: 1)]
                    : null,
              ),
              child: isSelected
                  ? Icon(Icons.check, color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white, size: 20)
                  : null,
            ),
            const SizedBox(height: 3),
            Text(
              _coloreLegenda(colore),
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? Colors.black87 : Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchTile(String title, String subtitle, IconData icon, bool value, Function(bool) onChanged) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: SwitchListTile(
        title: Row(
          children: [
            Icon(icon, color: value ? ThemeConstants.primaryColor : Colors.grey),
            SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontWeight: value ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: EdgeInsets.only(left: 40),
          child: Text(subtitle),
        ),
        value: value,
        onChanged: onChanged,
        contentPadding: EdgeInsets.zero,
        activeColor: ThemeConstants.primaryColor,
      ),
    );
  }
  
  @override
  void dispose() {
    _connectivitySub?.cancel();
    _dataController.dispose();
    _noteController.dispose();
    _noteSciamauturaController.dispose();
    _noteProblemiController.dispose();
    _numeroCelleRealiController.dispose();
    _pesoController.dispose();
    super.dispose();
  }
}