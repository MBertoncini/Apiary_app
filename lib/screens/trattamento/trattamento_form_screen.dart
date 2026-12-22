import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../constants/api_constants.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/loading_widget.dart';
import '../../widgets/error_widget.dart';
import '../apiario/widgets/apiario_map_widget.dart';
import '../../database/dao/controllo_arnia_dao.dart';
import '../../services/notification_service.dart';
import '../../l10n/app_strings.dart';
import '../../services/language_service.dart';

/// Tutte le arnie di [apiarioId], seguendo la paginazione DRF (`next`).
/// Con la sola prima pagina un apiario con piu' di 20 arnie appariva troncato.
/// Il filtro locale su `apiario` protegge dai server che ignorano ?apiario=
/// (in quel caso arriverebbero le arnie di tutti gli apiari dell'utente).
Future<List<dynamic>> caricaArnieApiario(
    ApiService api, int apiarioId) async {
  final list = await api.getAll('${ApiConstants.arnieUrl}?apiario=$apiarioId');
  return list
      .where((a) => a is Map && a['apiario'] == apiarioId)
      .toList();
}

class TrattamentoFormScreen extends StatefulWidget {
  final int? apiarioId;
  final int? arniaId; // Pre-selezione arnia specifica
  final int? trattamentoId; // Se fornito, siamo in modalità modifica

  const TrattamentoFormScreen({
    Key? key,
    this.apiarioId,
    this.arniaId,
    this.trattamentoId,
  }) : super(key: key);

  @override
  _TrattamentoFormScreenState createState() => _TrattamentoFormScreenState();
}

class _TrattamentoFormScreenState extends State<TrattamentoFormScreen> {
  AppStrings get _s =>
      Provider.of<LanguageService>(context, listen: false).strings;

  final _formKey = GlobalKey<FormState>();
  final DateFormat dateFormat = DateFormat('yyyy-MM-dd');
  late ApiService _apiService;
  late StorageService _storageService;

  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorMessage;

  // Dati del form
  int? _apiarioId;
  String? _apiarioNome;
  int? _tipoTrattamentoId;
  String _metodoApplicazione = 'altro';
  DateTime _dataInizio = DateTime.now();
  DateTime? _dataFine;
  String _note = '';
  bool _bloccoCovataAttivo = false;
  DateTime? _dataInizioBlocco;
  DateTime? _dataFineBlocco;
  String _metodoBlocco = '';
  String _noteBlocco = '';

  // Target: tutto l'apiario vs arnie specifiche
  bool _targetingSpecificArnie = false;
  List<dynamic> _arnieApiario = [];
  Set<int> _selectedArnieIds = {};
  bool _loadingArnie = false;
  bool _mapInteracting = false;
  Map<int, Map<String, dynamic>?> _ultimiControlli = {};

  // Dati per i dropdown
  List<dynamic> _apiari = [];
  List<dynamic> _tipiTrattamento = [];

  static const List<String> _metodiApplicazione = [
    'strisce',
    'gocciolato',
    'sublimato',
    'altro',
  ];

  String _metodoLabel(String metodo, AppStrings s) {
    switch (metodo) {
      case 'strisce':    return s.trattamentiMetodoStrisce;
      case 'gocciolato': return s.trattamentiMetodoGocciolato;
      case 'sublimato':  return s.trattamentiMetodoSublimato;
      default:           return s.arniaDetailChangeMotivoAltro;
    }
  }

  @override
  void initState() {
    super.initState();
    final authService = Provider.of<AuthService>(context, listen: false);
    _apiService = ApiService(authService);
    _storageService = Provider.of<StorageService>(context, listen: false);
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final cachedApiari = await _storageService.getStoredData('apiari');
    final cachedTipi = await _storageService.getStoredData('tipiTrattamento');
    if ((cachedApiari.isNotEmpty || cachedTipi.isNotEmpty) && mounted) {
      setState(() {
        if (cachedApiari.isNotEmpty) _apiari = cachedApiari;
        if (cachedTipi.isNotEmpty) _tipiTrattamento = cachedTipi;
        _isLoading = false;
      });
    }

    try {
      // getAll segue la paginazione DRF: con .get() solo i primi 20 elementi.
      final results = await Future.wait([
        _apiService.getAll(ApiConstants.apiariUrl),
        _apiService.getAll(ApiConstants.tipiTrattamentoUrl),
      ]);
      final apiariList = results[0];
      final tipiList = results[1];

      await Future.wait([
        _storageService.saveData('apiari', apiariList),
        _storageService.saveData('tipiTrattamento', tipiList),
      ]);

      if (mounted) {
        setState(() {
          _apiari = apiariList;
          _tipiTrattamento = tipiList;
        });
      }

      if (widget.apiarioId != null) {
        _apiarioId = widget.apiarioId;
        for (var apiario in _apiari) {
          if (apiario['id'] == _apiarioId) {
            _apiarioNome = apiario['nome'];
            break;
          }
        }
        if (widget.arniaId != null) {
          _targetingSpecificArnie = true;
          await _loadArnieForApiario(_apiarioId!);
          _selectedArnieIds = {widget.arniaId!};
        }
      }

      if (widget.trattamentoId != null) {
        final t = await _apiService
            .get('${ApiConstants.trattamentiUrl}${widget.trattamentoId}/');
        setState(() {
          _apiarioId = t['apiario'];
          _apiarioNome = t['apiario_nome'];
          _tipoTrattamentoId = t['tipo_trattamento'];
          _metodoApplicazione = t['metodo_applicazione'] ?? 'altro';
          _dataInizio = DateTime.parse(t['data_inizio']);
          if (t['data_fine'] != null) _dataFine = DateTime.parse(t['data_fine']);
          _note = t['note'] ?? '';
          _bloccoCovataAttivo =
              t['blocco_covata_attivo'] == true || t['blocco_covata_attivo'] == 1;
          if (t['data_inizio_blocco'] != null)
            _dataInizioBlocco = DateTime.parse(t['data_inizio_blocco']);
          if (t['data_fine_blocco'] != null)
            _dataFineBlocco = DateTime.parse(t['data_fine_blocco']);
          _metodoBlocco = t['metodo_blocco'] ?? '';
          _noteBlocco = t['note_blocco'] ?? '';
          if (t['arnie'] != null && (t['arnie'] as List).isNotEmpty) {
            _targetingSpecificArnie = true;
            _selectedArnieIds = Set<int>.from((t['arnie'] as List).cast<int>());
          }
        });
        if (_tipoTrattamentoId != null) _checkBloccoCovataRequirement();
        if (_targetingSpecificArnie && _apiarioId != null) {
          await _loadArnieForApiario(_apiarioId!);
        }
      }

      if (_tipoTrattamentoId != null) _checkBloccoCovataRequirement();
    } catch (e) {
      if (!mounted) return;
      if (_apiari.isEmpty && _tipiTrattamento.isEmpty) {
        setState(() {
          _errorMessage = _s.trattamentoFormError(e.toString());
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_s.trattamentoFormOfflineMsg)),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Carica le arnie dell'apiario. Con [rethrowErrors] l'errore risale al
  /// chiamante (salvataggio), altrimenti viene mostrato con uno SnackBar.
  Future<void> _loadArnieForApiario(int apiarioId,
      {bool rethrowErrors = false}) async {
    if (mounted) setState(() => _loadingArnie = true);
    try {
      final list = await caricaArnieApiario(_apiService, apiarioId);
      // Risposta arrivata dopo un cambio di apiario: le arnie del precedente
      // non devono sostituire quelle dell'apiario scelto ora.
      if (!mounted || _apiarioId != apiarioId) return;
      setState(() => _arnieApiario = list);
      await _loadUltimiControlli(list, apiarioId);
    } catch (e) {
      if (rethrowErrors) rethrow;
      if (mounted && _apiarioId == apiarioId) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_s.trattamentoFormError(e.toString()))));
      }
    } finally {
      if (mounted && _apiarioId == apiarioId) {
        setState(() => _loadingArnie = false);
      }
    }
  }

  Future<void> _loadUltimiControlli(List<dynamic> arnie, int apiarioId) async {
    final dao = ControlloArniaDao();
    final Map<int, Map<String, dynamic>?> map = {};
    try {
      for (final arnia in arnie) {
        final id = arnia['id'] as int?;
        if (id != null) map[id] = await dao.getLatestByArnia(id);
      }
    } catch (_) {
      // Solo informativo (ultimo controllo locale): non blocca la lista arnie.
    }
    if (mounted && _apiarioId == apiarioId) {
      setState(() => _ultimiControlli = map);
    }
  }

  void _checkBloccoCovataRequirement() {
    if (_tipoTrattamentoId == null) return;
    for (var tipo in _tipiTrattamento) {
      if (tipo['id'] == _tipoTrattamentoId) {
        if (tipo['richiede_blocco_covata'] == true && !_bloccoCovataAttivo) {
          setState(() {
            _bloccoCovataAttivo = true;
            if (_dataInizioBlocco == null) _dataInizioBlocco = _dataInizio;
            if (_dataFineBlocco == null &&
                (tipo['giorni_blocco_covata'] ?? 0) > 0) {
              _dataFineBlocco = _dataInizioBlocco!
                  .add(Duration(days: tipo['giorni_blocco_covata']));
            }
            if (_metodoBlocco.isEmpty && tipo['nota_blocco_covata'] != null) {
              _metodoBlocco = 'Ingabbiamento regina';
              _noteBlocco = tipo['nota_blocco_covata'];
            }
          });
        }
        break;
      }
    }
  }

  Future<void> _showCreateTipoDialog() async {
    final formKey = GlobalKey<FormState>();
    final nomeCtrl = TextEditingController();
    final principioAttivoCtrl = TextEditingController();
    final tempoSospensioneCtrl = TextEditingController(text: '0');
    final descrizioneCtrl = TextEditingController();
    bool richiedeBlocco = false;
    int giorniBlocco = 21;
    final giorniBloccoCtrl = TextEditingController(text: '21');

    final s = _s;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.trattamentoFormNewProductTitle),
          scrollable: true,
          content: SizedBox(
            width: double.maxFinite,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Nome prodotto — obbligatorio
                  TextFormField(
                    controller: nomeCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: s.trattamentoFormLblProductName,
                      hintText: s.trattamentoFormHintProductName,
                      border: const OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? s.trattamentoFormValidateCampoObbligatorio : null,
                  ),
                  const SizedBox(height: 12),

                  // Principio attivo — obbligatorio
                  TextFormField(
                    controller: principioAttivoCtrl,
                    decoration: InputDecoration(
                      labelText: s.trattamentoFormLblPrincipioAttivo,
                      hintText: s.trattamentoFormHintPrincipioAttivo,
                      border: const OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? s.trattamentoFormValidateCampoObbligatorio : null,
                  ),
                  const SizedBox(height: 12),

                  // Tempo di sospensione — default 0, rilevante per sicurezza alimentare
                  TextFormField(
                    controller: tempoSospensioneCtrl,
                    decoration: InputDecoration(
                      labelText: s.trattamentoFormLblGiorniSosp,
                      hintText: s.trattamentoFormHintGiorniSosp,
                      border: const OutlineInputBorder(),
                      suffixText: 'gg',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      if (int.tryParse(v.trim()) == null || int.parse(v.trim()) < 0)
                        return s.trattamentoFormValidateNumeroGe0;
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),

                  // Descrizione — opzionale
                  TextFormField(
                    controller: descrizioneCtrl,
                    decoration: InputDecoration(
                      labelText: s.trattamentoFormLblDescrizione,
                      border: const OutlineInputBorder(),
                    ),
                    maxLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 12),

                  // Richiede blocco covata
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.trattamentoFormBloccoCovataReq),
                    value: richiedeBlocco,
                    onChanged: (v) => setDialogState(() => richiedeBlocco = v),
                  ),

                  // Giorni blocco covata — visibile solo se richiede_blocco
                  if (richiedeBlocco) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: giorniBloccoCtrl,
                      decoration: InputDecoration(
                        labelText: s.trattamentoFormLblDurataBlockco,
                        border: const OutlineInputBorder(),
                        suffixText: 'gg',
                      ),
                      keyboardType: TextInputType.number,
                      onChanged: (v) =>
                          giorniBlocco = int.tryParse(v) ?? giorniBlocco,
                      validator: (v) {
                        if (!richiedeBlocco) return null;
                        if (v == null || int.tryParse(v.trim()) == null || int.parse(v.trim()) <= 0)
                          return s.trattamentoFormValidateNumeroGt0;
                        return null;
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.dialogCancelBtn),
            ),
            ElevatedButton(
              onPressed: () async {
                if (!(formKey.currentState?.validate() ?? false)) return;
                Navigator.pop(ctx);
                try {
                  final payload = <String, dynamic>{
                    'nome': nomeCtrl.text.trim(),
                    'principio_attivo': principioAttivoCtrl.text.trim(),
                    'tempo_sospensione':
                        int.tryParse(tempoSospensioneCtrl.text.trim()) ?? 0,
                    'richiede_blocco_covata': richiedeBlocco,
                    'giorni_blocco_covata':
                        richiedeBlocco ? (int.tryParse(giorniBloccoCtrl.text.trim()) ?? 21) : 0,
                  };
                  if (descrizioneCtrl.text.trim().isNotEmpty) {
                    payload['descrizione'] = descrizioneCtrl.text.trim();
                  }

                  final newTipo = await _apiService.post(
                    ApiConstants.tipiTrattamentoUrl,
                    payload,
                  );
                  if (newTipo != null && newTipo['id'] != null) {
                    setState(() {
                      _tipiTrattamento = [..._tipiTrattamento, newTipo];
                      _tipoTrattamentoId = newTipo['id'];
                    });
                    await _storageService.saveData(
                        'tipiTrattamento', _tipiTrattamento);
                    _checkBloccoCovataRequirement();
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(_s.trattamentoFormNewProductError(e.toString()))),
                    );
                  }
                }
              },
              child: Text(s.trattamentoFormBtnCreateProduct),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveTrattamento() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _formKey.currentState?.save();

    final s = _s;
    if (_apiarioId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.trattamentoFormSelectApiarioMsg)));
      return;
    }
    if (_tipoTrattamentoId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.trattamentoFormSelectTypeMsg)));
      return;
    }
    if (_targetingSpecificArnie && _selectedArnieIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.trattamentoFormSelectArnieMsg)));
      return;
    }

    setState(() => _isSaving = true);

    try {
      final Map<String, dynamic> data = {
        'apiario': _apiarioId,
        'tipo_trattamento': _tipoTrattamentoId,
        'metodo_applicazione': _metodoApplicazione,
        'data_inizio': dateFormat.format(_dataInizio),
        'stato': 'programmato',
        'note': _note,
        'blocco_covata_attivo': _bloccoCovataAttivo,
      };

      // Materializza sempre la lista arnie: anche per "tutto l'apiario" salviamo
      // gli id correnti delle arnie, così uno split parziale futuro è sempre possibile.
      List<int> arnieDaSalvare;
      if (_targetingSpecificArnie && _selectedArnieIds.isNotEmpty) {
        arnieDaSalvare = _selectedArnieIds.toList();
      } else {
        if (_arnieApiario.isEmpty) {
          // Se il caricamento fallisce il salvataggio si ferma con l'errore
          // visibile, invece di salvare il trattamento senza arnie.
          await _loadArnieForApiario(_apiarioId!, rethrowErrors: true);
        }
        arnieDaSalvare = _arnieApiario
            .map<int?>((a) => a['id'] as int?)
            .whereType<int>()
            .toList();
      }
      if (arnieDaSalvare.isNotEmpty) {
        data['arnie'] = arnieDaSalvare;
      }
      if (_dataFine != null) data['data_fine'] = dateFormat.format(_dataFine!);
      if (_bloccoCovataAttivo) {
        if (_dataInizioBlocco != null)
          data['data_inizio_blocco'] = dateFormat.format(_dataInizioBlocco!);
        if (_dataFineBlocco != null)
          data['data_fine_blocco'] = dateFormat.format(_dataFineBlocco!);
        data['metodo_blocco'] = _metodoBlocco;
        data['note_blocco'] = _noteBlocco;
      }

      if (widget.trattamentoId != null) {
        await _apiService.put(
            '${ApiConstants.trattamentiUrl}${widget.trattamentoId}/', data);
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(s.trattamentoFormUpdatedOk)));
      } else {
        final result = await _apiService.post(ApiConstants.trattamentiUrl, data);
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(s.trattamentoFormCreatedOk)));
        _scheduleTrattamentoNotifications(result);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.trattamentoFormError(e.toString()))));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _scheduleTrattamentoNotifications(dynamic result) {
    if (result == null || result['id'] == null) return;
    final int id = result['id'];
    final notif = NotificationService();

    // 1. Notifica rimozione trattamento: usa dataFine se impostata, altrimenti
    //    dataInizio + tempo_sospensione dal tipo trattamento.
    DateTime? dataRimozione = _dataFine;
    if (dataRimozione == null && _tipoTrattamentoId != null) {
      final tipoData = _tipiTrattamento.firstWhere(
        (t) => t['id'] == _tipoTrattamentoId,
        orElse: () => <String, dynamic>{},
      );
      final int giorni = (tipoData['tempo_sospensione'] as int?) ?? 0;
      if (giorni > 0) {
        dataRimozione = _dataInizio.add(Duration(days: giorni));
      }
    }
    if (dataRimozione != null) {
      final tipoNome = _tipiTrattamento
          .firstWhere((t) => t['id'] == _tipoTrattamentoId,
              orElse: () => <String, dynamic>{})['nome'] as String? ??
          'trattamento';
      notif.scheduleRimozioneTrattamentoReminder(
        trattamentoId: id,
        tipoTrattamento: tipoNome,
        apiarioNome: _apiarioNome ?? '',
        scheduledDate: dataRimozione,
      );
    }

    // 2. Notifica sgabbiamento regina (fine blocco covata)
    if (_bloccoCovataAttivo) {
      final dataFine = _dataFineBlocco ??
          (_dataInizioBlocco != null
              ? _dataInizioBlocco!.add(const Duration(days: 21))
              : null);
      if (dataFine != null) {
        notif.scheduleBloccoCovataReminder(
          trattamentoId: id,
          apiarioNome: _apiarioNome ?? '',
          dataFineBlocco: dataFine,
        );
      }
    }
  }

  // ──────────────────────────────────────────────────────────────
  // BUILD
  // ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    Provider.of<LanguageService>(context); // rebuild on language change
    final s = _s;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.trattamentoId != null
            ? s.trattamentoFormTitleEdit
            : s.trattamentoFormTitleNew),
      ),
      body: _isLoading
          ? LoadingWidget(message: s.trattamentoDetailLblCaricamento)
          : _errorMessage != null
              ? ErrorDisplayWidget(
                  errorMessage: _errorMessage!, onRetry: _loadInitialData)
              : SingleChildScrollView(
                  physics: _mapInteracting
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  padding: const EdgeInsets.all(16),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildApiarioSection(),
                        const SizedBox(height: 16),
                        _buildTargetSection(),
                        const SizedBox(height: 16),
                        _buildTipoTrattamentoSection(),
                        const SizedBox(height: 16),
                        _buildMetodoSection(),
                        const SizedBox(height: 16),
                        _buildDateSection(),
                        const SizedBox(height: 16),
                        TextFormField(
                          decoration: InputDecoration(
                            labelText: s.trattamentoFormLblNote,
                            hintText: s.trattamentoFormHintNote,
                            border: const OutlineInputBorder(),
                          ),
                          initialValue: _note,
                          maxLines: 3,
                          onSaved: (v) => _note = v ?? '',
                        ),
                        const SizedBox(height: 24),
                        _buildBloccoCovataCard(),
                        const SizedBox(height: 24),
                        ElevatedButton(
                          onPressed: _isSaving ? null : _saveTrattamento,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: _isSaving
                                ? const CircularProgressIndicator(
                                    color: Colors.white)
                                : Text(
                                    widget.trattamentoId != null
                                        ? s.trattamentoFormBtnUpdate
                                        : s.trattamentoFormBtnCreate,
                                    style: const TextStyle(fontSize: 16),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }

  // ──── Apiario ────

  Widget _buildApiarioSection() {
    final s = _s;
    if (_apiarioId == null) {
      return DropdownButtonFormField<int>(
        decoration: InputDecoration(
          labelText: s.labelApiario,
          border: const OutlineInputBorder(),
        ),
        hint: Text(s.trattamentoFormSelectApiarioMsg),
        value: _apiarioId,
        items: _apiari.map<DropdownMenuItem<int>>((a) {
          return DropdownMenuItem<int>(
            value: a['id'] as int,
            child: Text(a['nome'] as String),
          );
        }).toList(),
        onChanged: (value) {
          setState(() {
            _apiarioId = value;
            _apiarioNome = _apiari
                .firstWhere((a) => a['id'] == value,
                    orElse: () => {'nome': ''})['nome'];
            _arnieApiario = [];
            _selectedArnieIds = {};
          });
          if (value != null && _targetingSpecificArnie) {
            _loadArnieForApiario(value);
          }
        },
        validator: (v) => v == null ? s.trattamentoFormSelectApiarioMsg : null,
      );
    }
    return InputDecorator(
      decoration: InputDecoration(
        labelText: s.labelApiario,
        border: const OutlineInputBorder(),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(_apiarioNome ?? 'Apiario $_apiarioId'),
          if (widget.apiarioId == null)
            IconButton(
              icon: const Icon(Icons.edit, size: 18),
              onPressed: () => setState(() {
                _apiarioId = null;
                _apiarioNome = null;
                _arnieApiario = [];
                _selectedArnieIds = {};
              }),
            ),
        ],
      ),
    );
  }

  // ──── Target: tutto apiario vs arnie specifiche ────

  Widget _buildTargetSection() {
    final s = _s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.trattamentoFormLblApplica,
            style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(
              value: false,
              label: Text(s.trattamentoFormApplicaTutto),
              icon: const Icon(Icons.hive),
            ),
            ButtonSegment(
              value: true,
              label: Text(s.trattamentoFormApplicaSpecifiche),
              icon: const Icon(Icons.select_all),
            ),
          ],
          selected: {_targetingSpecificArnie},
          onSelectionChanged: (s) {
            final v = s.first;
            setState(() {
              _targetingSpecificArnie = v;
              if (v && _apiarioId != null && _arnieApiario.isEmpty) {
                _loadArnieForApiario(_apiarioId!);
              }
              if (!v) _selectedArnieIds = {};
            });
          },
        ),
        if (_targetingSpecificArnie) ...[
          const SizedBox(height: 12),
          _buildArnieSelector(),
        ],
      ],
    );
  }

  Widget _buildArnieSelector() {
    final s = _s;
    if (_apiarioId == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(s.trattamentoFormSelectPrimaApiario,
            style: const TextStyle(color: Colors.orange)),
      );
    }
    if (_loadingArnie) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_arnieApiario.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(s.trattamentoFormNoArnie,
            style: const TextStyle(color: Colors.grey)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Listener(
        onPointerDown: (_) => setState(() => _mapInteracting = true),
        onPointerUp: (_) => setState(() => _mapInteracting = false),
        onPointerCancel: (_) => setState(() => _mapInteracting = false),
        child: SizedBox(
          height: 300,
          child: ApiarioMapWidget(
            arnie: _arnieApiario,
            apiarioId: _apiarioId!,
            selectionMode: true,
            selectedArnieIds: _selectedArnieIds,
            ultimiControlli: _ultimiControlli,
            onArniaTap: (id) {
              setState(() {
                if (_selectedArnieIds.contains(id)) {
                  _selectedArnieIds.remove(id);
                } else {
                  _selectedArnieIds.add(id);
                }
              });
            },
            onAddArnia: () {},
          ),
        ),
      ),
    );
  }

  // ──── Tipo trattamento con pulsante "+" ────

  Widget _buildTipoTrattamentoSection() {
    final s = _s;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: DropdownButtonFormField<int>(
            decoration: InputDecoration(
              labelText: s.trattamentoFormLblProdotto,
              border: const OutlineInputBorder(),
            ),
            hint: Text(s.trattamentoFormHintProdotto),
            value: _tipoTrattamentoId,
            items: _tipiTrattamento.map<DropdownMenuItem<int>>((tipo) {
              return DropdownMenuItem<int>(
                value: tipo['id'] as int,
                child: Text(tipo['nome'] as String),
              );
            }).toList(),
            onChanged: (value) {
              setState(() => _tipoTrattamentoId = value);
              _checkBloccoCovataRequirement();
            },
            validator: (v) =>
                v == null ? s.trattamentoFormSelectTypeMsg : null,
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: s.trattamentoFormNewProductTitle,
          child: SizedBox(
            height: 56,
            child: OutlinedButton(
              onPressed: _showCreateTipoDialog,
              child: const Icon(Icons.add),
            ),
          ),
        ),
      ],
    );
  }

  // ──── Metodo applicazione ────

  Widget _buildMetodoSection() {
    final s = _s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.trattamentoFormLblMetodoApplicazione,
            style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: _metodiApplicazione.map((m) {
            return ChoiceChip(
              label: Text(_metodoLabel(m, s)),
              selected: _metodoApplicazione == m,
              onSelected: (_) => setState(() => _metodoApplicazione = m),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ──── Date ────

  Widget _buildDateSection() {
    final s = _s;
    return Column(
      children: [
        _buildDatePicker(
          label: s.trattamentoFormDataInizio,
          value: _dataInizio,
          firstDate: DateTime.now().subtract(const Duration(days: 365)),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          onPicked: (d) {
            setState(() {
              _dataInizio = d;
              if (_bloccoCovataAttivo && _dataInizioBlocco == null)
                _dataInizioBlocco = d;
            });
          },
        ),
        const SizedBox(height: 16),
        _buildOptionalDatePicker(
          label: s.trattamentoFormDataFine,
          value: _dataFine,
          firstDate: _dataInizio,
          lastDate: DateTime.now().add(const Duration(days: 365)),
          onPicked: (d) => setState(() => _dataFine = d),
          onCleared: () => setState(() => _dataFine = null),
          notSetLabel: s.arniaDetailInfoNonSpecificata,
        ),
      ],
    );
  }

  // ──── Blocco covata ────

  Widget _buildBloccoCovataCard() {
    final s = _s;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.trattamentoDetailLblBloccoCovata,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            SwitchListTile(
              title: Text(s.trattamentoFormBloccoCovataActive),
              value: _bloccoCovataAttivo,
              contentPadding: EdgeInsets.zero,
              onChanged: (v) => setState(() {
                _bloccoCovataAttivo = v;
                if (v && _dataInizioBlocco == null)
                  _dataInizioBlocco = _dataInizio;
              }),
            ),
            if (_bloccoCovataAttivo) ...[
              const SizedBox(height: 16),
              _buildDatePicker(
                label: s.trattamentoFormLblDataInizioBlocco,
                value: _dataInizioBlocco ?? _dataInizio,
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                onPicked: (d) => setState(() {
                  final oldStart = _dataInizioBlocco;
                  _dataInizioBlocco = d;
                  if (_dataFineBlocco != null && oldStart != null) {
                    final dur = _dataFineBlocco!.difference(oldStart).inDays;
                    _dataFineBlocco = d.add(Duration(days: dur));
                  }
                }),
              ),
              const SizedBox(height: 16),
              _buildOptionalDatePicker(
                label: s.trattamentoFormLblDataFineBlocco,
                value: _dataFineBlocco,
                firstDate: _dataInizioBlocco ?? _dataInizio,
                lastDate: DateTime.now().add(const Duration(days: 365)),
                onPicked: (d) => setState(() => _dataFineBlocco = d),
                onCleared: () => setState(() => _dataFineBlocco = null),
                firstDateError: s.trattamentoFormErrFirstDateBlocco,
                requireFirstDate: _dataInizioBlocco == null,
                notSetLabel: s.arniaDetailInfoNonSpecificata,
              ),
              const SizedBox(height: 16),
              TextFormField(
                decoration: InputDecoration(
                  labelText: s.trattamentoFormLblMetodoBlocco,
                  hintText: s.trattamentoFormHintMetodoBlocco,
                  border: const OutlineInputBorder(),
                ),
                initialValue: _metodoBlocco,
                onSaved: (v) => _metodoBlocco = v ?? '',
              ),
              const SizedBox(height: 16),
              TextFormField(
                decoration: InputDecoration(
                  labelText: s.trattamentoFormLblNoteBloccoCovata,
                  hintText: s.trattamentoFormHintNoteBlocco,
                  border: const OutlineInputBorder(),
                ),
                initialValue: _noteBlocco,
                maxLines: 3,
                onSaved: (v) => _noteBlocco = v ?? '',
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ──── Helper date pickers ────

  Widget _buildDatePicker({
    required String label,
    required DateTime value,
    required DateTime firstDate,
    required DateTime lastDate,
    required ValueChanged<DateTime> onPicked,
  }) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: firstDate,
          lastDate: lastDate,
        );
        if (d != null) onPicked(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(dateFormat.format(value)),
            const Icon(Icons.calendar_today),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionalDatePicker({
    required String label,
    required DateTime? value,
    required DateTime firstDate,
    required DateTime lastDate,
    required ValueChanged<DateTime> onPicked,
    required VoidCallback onCleared,
    bool requireFirstDate = false,
    String firstDateError = '',
    String notSetLabel = '—',
  }) {
    return InkWell(
      onTap: () async {
        if (requireFirstDate) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(firstDateError)));
          return;
        }
        final d = await showDatePicker(
          context: context,
          initialDate: value ?? firstDate.add(const Duration(days: 7)),
          firstDate: firstDate,
          lastDate: lastDate,
        );
        if (d != null) onPicked(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(value != null ? dateFormat.format(value) : notSetLabel),
            Row(children: [
              if (value != null)
                GestureDetector(
                  onTap: onCleared,
                  child: const Icon(Icons.clear, size: 20),
                ),
              const SizedBox(width: 4),
              const Icon(Icons.calendar_today),
            ]),
          ],
        ),
      ),
    );
  }
}
