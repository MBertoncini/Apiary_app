import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../l10n/app_strings.dart';
import '../../services/language_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CHANGELOG - aggiorna questa mappa prima di ogni release
// Chiave: build number (il numero dopo '+' in pubspec.yaml, es. 1.0.1+8 → 8)
// ─────────────────────────────────────────────────────────────────────────────
const Map<int, _ReleaseNotes> _changelog = {
  26: _ReleaseNotes(
    version: '1.0.8',
    buildNumber: 26,
    date: '22 Dicembre 2026',
    notes: [
      _Note('📈', 'Nuovo', 'Grafico del peso - Nel dettaglio dell\'arnia vedi l\'andamento del peso, con melari, smielature e nutrizioni segnati sulla linea. Compare quando ci sono pesate in almeno due giorni'),
    ],
  ),
  25: _ReleaseNotes(
    version: '1.0.7',
    buildNumber: 25,
    date: '22 Dicembre 2026',
    notes: [
      _Note('⚖️', 'Nuovo', 'Peso dell\'arnia - Nei controlli puoi annotare il peso: negli elenchi vedi anche la differenza dal controllo precedente'),
      _Note('🍯', 'Nuovo', 'Produzione per arnia - Nel dettaglio di una smielatura trovi i kg di ogni arnia, che puoi correggere a mano'),
      _Note('🌍', 'Nuovo', 'Ambiente dell\'apiario - Altitudine, esposizione e copertura del suolo nella scheda dell\'apiario'),
      _Note('📡', 'Fix', 'Controlli fatti senza rete - I controlli creati o modificati offline arrivano al sito appena torna la connessione, senza essere sovrascritti'),
      _Note('🐝', 'Fix', 'Telaini precaricati - Il nuovo controllo riprende covata e scorte dal precedente anche quando questo ha solo i conteggi'),
      _Note('💊', 'Fix', 'Trattamenti - Nel form compaiono tutte le arnie dell\'apiario, non solo le prime 20, e sempre quelle dell\'apiario scelto'),
      _Note('☁️', 'Fix', 'Meteo - Lo storico mostra tutti i giorni del periodo e il meteo resta leggibile anche se il servizio non risponde'),
      _Note('🛒', 'Fix', 'Vendite e cantina - Modificando una vendita le righe non si duplicano più e i vasetti in cantina restano allineati'),
      _Note('⚡', 'Miglioramento', 'Apertura dell\'apiario più rapida - I controlli di tutte le arnie si caricano in una sola richiesta'),
    ],
  ),
  24: _ReleaseNotes(
    version: '1.0.6',
    buildNumber: 24,
    date: '10 Novembre 2026',
    notes: [
      _Note('🍯', 'Nuovo', 'Telaino misto - Nei controlli puoi segnare un telaino con covata e scorte insieme: conta in entrambi i totali, come sul sito'),
      _Note('🎨', 'Nuovo', 'Colore personalizzato dell\'arnia - Scegliendo "Altro" come colore si apre un selettore per impostare la tinta che vuoi'),
      _Note('💊', 'Fix', 'Trattamenti - Nel dettaglio di un trattamento le arnie compaiono con il loro numero, in ordine, e non più con un codice interno'),
      _Note('🤖', 'Fix', 'Assistente AI con chiave personale - Se hai inserito la tua chiave Gemini, la chat non si ferma più al limite giornaliero del piano, come già succedeva per la voce'),
      _Note('📊', 'Fix', 'Domande AI nelle statistiche - Il contatore mostra le tue domande di oggi e il limite del tuo piano, e la tua chiave Groq personale viene ora usata davvero'),
    ],
  ),
  23: _ReleaseNotes(
    version: '1.0.5',
    buildNumber: 23,
    date: '06 Novembre 2026',
    notes: [
      _Note('📜', 'Nuovo', 'Controlli più vecchi - Nella scheda di un\'arnia l\'app mostra i controlli degli ultimi 3 mesi: in fondo all\'elenco il pulsante "Carica controlli più vecchi" recupera tutto lo storico, che poi resta disponibile anche offline'),
    ],
  ),
  22: _ReleaseNotes(
    version: '1.0.5',
    buildNumber: 22,
    date: '06 Novembre 2026',
    notes: [
      _Note('🔄', 'Fix', 'App e sito sempre allineati - Quello che elimini dal sito (per esempio un controllo) ora sparisce anche dall\'app alla sincronizzazione successiva, invece di restare in elenco'),
      _Note('🐝', 'Fix', 'Nomi delle colonie - Le colonie si riconoscono dall\'arnia o dal nucleo in cui vivono ("Colonia · Arnia 3"), come sul sito, invece che da un numero interno che non partiva da 1. Nella storia di un\'arnia le colonie sono numerate 1, 2, 3… in ordine di insediamento'),
    ],
  ),
  21: _ReleaseNotes(
    version: '1.0.4',
    buildNumber: 21,
    date: '02 Novembre 2026',
    notes: [
      _Note('📊', 'Nuovo', 'Esporta i tuoi dati in Excel - Dal menu laterale apri "Esporta dati (Excel)": l\'app crea un file con un foglio per ogni sezione (apiari, arnie, colonie, controlli, regine, trattamenti, varroa, alimentazioni, melari, smielature, invasettamenti, vendite, pagamenti, attrezzature e spese). Puoi filtrare per apiario e per anno, scegliere le sezioni e poi salvare il file o condividerlo via email, Drive o WhatsApp'),
      _Note('🔩', 'Fix', 'Colonie da alimentare - Nella scelta delle colonie non compaiono più arnie ripetute o già eliminate'),
    ],
  ),
  20: _ReleaseNotes(
    version: '1.0.3',
    buildNumber: 20,
    date: '10 Settembre 2026',
    notes: [
      _Note('🐝', 'Nuovo', 'Alimentazione per più colonie - Registra la stessa nutrizione per più famiglie o per tutto l\'apiario in un colpo solo: scegli l\'apiario, spunta le colonie (o "Tutte") e salva una volta sola'),
      _Note('📊', 'Nuovo', 'Analisi delle alimentazioni - La scheda "Analisi" mostra kg totali, colonie servite e la ripartizione per tipo di alimento, scopo, apiario e colonia, con i filtri per anno e per tipo'),
      _Note('✏️', 'Miglioramento', 'Alimentazioni modificabili - Tocca un\'alimentazione per aprire il dettaglio con le note complete e i pulsanti per modificarla o eliminarla, senza doverla reinserire da capo'),
      _Note('🍯', 'Miglioramento', 'Alimentazioni nel menu - Le alimentazioni hanno ora una voce dedicata nel menu laterale, oltre al pulsante nella scheda di dettaglio della colonia'),
      _Note('🐝', 'Miglioramento', 'Livelli AI nel menu - La voce "Livelli AI" è sempre nel menu laterale, con l\'illustrazione animata del tuo livello: uovo, larva o ape. Prima compariva solo come proposta di upgrade dentro le impostazioni'),
      _Note('🔩', 'Fix', 'Smielature senza melari - I melari selezionati durante la registrazione di una smielatura venivano scartati dal server: la smielatura nasceva vuota e i melari restavano "da smielare". Ora vengono collegati e marcati correttamente'),
      _Note('🔩', 'Fix', 'Melari da smielare - Il contatore si azzera dopo la smielatura dei melari rimossi, senza numeri che restano appesi'),
      _Note('🔩', 'Fix', 'Melari sulle arnie - Dopo aver rimosso o spostato un melario, alla riapertura dell\'app i melari non spariscono più dalla colonna della loro arnia'),
      _Note('🔩', 'Fix', 'Scelta delle colonie - Nell\'inserimento multiplo le caselle mostravano tutte "arnia": ora riportano il numero dell\'arnia o del nucleo, in ordine, e le colonie chiuse non compaiono più'),
    ],
  ),
  19: _ReleaseNotes(
    version: '1.0.3',
    buildNumber: 19,
    date: '20 Luglio 2026',
    notes: [
      _Note('🔔', 'Nuovo', 'Centro notifiche - Un campanello nel menu laterale raccoglie gli avvisi e le comunicazioni, con il numero di messaggi non letti sempre in vista'),
      _Note('🔮', 'Nuovo', 'Previsioni colonia - Nel dettaglio della colonia trovi una stima del rischio sciamatura e della produzione di miele attesa, con il livello di confidenza sempre indicato: con pochi dati alle spalle la stima è segnalata come preliminare'),
      _Note('🍯', 'Nuovo', 'Registro alimentazioni - Annota nutrizioni e somministrazioni: apri una colonia e tocca il pulsante "Alimentazioni" nella sua scheda di dettaglio'),
      _Note('🚚', 'Nuovo', 'Spostamenti e nomadismo - Tieni traccia dei trasferimenti delle colonie, così lo storico di ogni famiglia resta completo anche quando cambia postazione'),
      _Note('🐝', 'Miglioramento', 'Livelli AI rinnovati - I piani si chiamano ora Uovo, Larva e Ape, con nuove illustrazioni animate ispirate al ciclo vitale dell\'ape: le vedi aprendo i Livelli AI da Impostazioni o dalla chat. Cambiano i nomi e la grafica, non quello che puoi fare'),
      _Note('🔄', 'Miglioramento', 'Aggiornamenti automatici - L\'app segnala da sé quando è disponibile una nuova versione sul Play Store'),
      _Note('🔩', 'Fix', 'Disposizione telaini - la posizione scelta viene ora rispettata sia in inserimento che in modifica: diaframmi e fogli cerei restano dove li hai messi e non vengono più riordinati da soli'),
      _Note('👥', 'Fix', 'Elenco clienti - risolto il limite che ne mostrava solo venti e che faceva sembrare i nuovi inseriti come sostituti dei vecchi'),
    ],
  ),
  17: _ReleaseNotes(
    version: '1.0.2',
    buildNumber: 17,
    date: '14 Maggio 2026',
    notes: [
      _Note('📡', 'Nuovo', 'NFC Completo - Supporto totale ai tag sia dentro che fuori dall\'app (Deep Linking) per un\'apertura immediata delle arnie'),
      _Note('☁️', 'Nuovo', 'Storico Meteo - Visualizza l\'andamento climatico degli ultimi giorni per correlare meteo e comportamento delle api'),
      _Note('🩺', 'Nuovo', 'Controllo Varroa - Aggiunti nuovi tipi di telaino (es. telaino trappola) per una gestione più efficace dei trattamenti'),
    ],
  ),
  16: _ReleaseNotes(
    version: '1.0.2',
    buildNumber: 16,
    date: '07 Maggio 2026',
    notes: [
      _Note('🌳', 'Nuovo', 'Genealogia regine - albero interattivo che ricostruisce le linee madre→figlia con filtro per apiario'),
      _Note('📡', 'Nuovo', 'Lettura NFC - tocca un tag per aprire l\'arnia: in Impostazioni puoi scegliere se proseguire a mano o avviare subito il comando vocale'),
      _Note('👑', 'Miglioramento', 'Schermata regina più ricca - nuovi campi colonia, regina madre e indicatore "sospetta assente" con banner di allerta'),
      _Note('🍯', 'Miglioramento', 'Cantina e melari - flussi di smielatura, vasetti e maturatori rivisti per un inserimento più veloce'),
    ],
  ),
  10: _ReleaseNotes(
    version: '1.0.1',
    buildNumber: 10,
    date: '27 Aprile 2026',
    notes: [
      _Note('🎙️', 'Nuovo', 'Audio multimodale - registrazione migliorata con gestione batch e code offline per i comandi vocali'),
      _Note('🔑', 'Nuovo', 'Personal Key - i tester e gli utenti esperti possono ora configurare la propria chiave API Gemini nelle impostazioni'),
      _Note('🍯', 'Miglioramento', 'Database Melari - upgrade v7 con nuovi campi per peso stimato, escludi-regina e stato dei favi'),
      _Note('📈', 'Miglioramento', 'Dashboard Statistiche - aggiunto widget "Andamento Covata" e ottimizzazione della cache per caricamenti più rapidi'),
    ],
  ),
  8: _ReleaseNotes(
    version: '1.0.1',
    buildNumber: 8,
    date: '02 Aprile 2026',
    notes: [
      _Note('🗺️', 'Nuovo', 'Nomadismo - pianifica gli spostamenti dell\'apiario con mappa interattiva e suggerimenti fioriture'),
      _Note('🌿', 'Nuovo', 'Mappa vegetazione OSM - visualizza le fioriture selvatiche attorno ai tuoi apiari'),
      _Note('🎤', 'Miglioramento', 'Comandi vocali più precisi con migliore gestione del contesto arnia'),
      _Note('⚡', 'Miglioramento', 'Schermata di dettaglio apiario più veloce con caricamento scheletro'),
      _Note('🔧', 'Fix', 'Risolto problema di sincronizzazione controlli dopo aggiornamento offline'),
    ],
  ),
  // ── Template per release future ────────────────────────────────────────────
  // 9: _ReleaseNotes(
  //   version: '1.0.1',
  //   buildNumber: 11,
  //   date: '02 Maggio 2026',
  //   notes: [
  //     _Note('✨', 'Nuovo', 'Descrizione funzionalità'),
  //     _Note('🔧', 'Fix', 'Descrizione correzione'),
  //   ],
  // ),
};

const String _prefKeyLastSeenBuild = 'last_seen_build_number';

// ─────────────────────────────────────────────────────────────────────────────

class WhatsNewScreen extends StatefulWidget {
  /// Build number fino al quale mostrare le note (inclusivo).
  final int currentBuild;

  /// Ultimo build che l'utente ha già visto (escluso dalla visualizzazione).
  final int lastSeenBuild;

  const WhatsNewScreen({
    super.key,
    required this.currentBuild,
    required this.lastSeenBuild,
  });

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  static const Color _primaryColor = Color(0xFFD3A121);
  static const Color _bgColor = Color(0xFFF8F5E6);
  static const Color _darkBrown = Color(0xFF3A2E21);
  static const Color _cardBorder = Color(0xFFEAD9BF);
  static const Color _textBody = Color(0xFF5A4030);

  AppStrings get _s => Provider.of<LanguageService>(context, listen: false).strings;

  /// Raccoglie tutte le release da mostrare (build > lastSeen && <= current),
  /// ordinate dalla più recente alla più vecchia.
  List<_ReleaseNotes> get _releasesToShow {
    return _changelog.entries
        .where((e) => e.key > widget.lastSeenBuild && e.key <= widget.currentBuild)
        .map((e) => e.value)
        .toList()
      ..sort((a, b) => b.buildNumber.compareTo(a.buildNumber));
  }

  Future<void> _dismiss() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefKeyLastSeenBuild, widget.currentBuild);
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/dashboard');
  }

  @override
  Widget build(BuildContext context) {
    Provider.of<LanguageService>(context);
    final releases = _releasesToShow;

    return Scaffold(
      backgroundColor: _bgColor,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: releases.isEmpty
                  ? _buildEmpty()
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: releases.length,
                      itemBuilder: (_, i) => _buildReleaseCard(releases[i], isFirst: i == 0),
                    ),
            ),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _cardBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _primaryColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _s.whatsNewBadge,
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _s.whatsNewTitle,
            style: GoogleFonts.caveat(
              fontSize: 34,
              fontWeight: FontWeight.bold,
              color: _darkBrown,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _s.whatsNewSubtitle,
            style: GoogleFonts.poppins(fontSize: 13, color: _textBody),
          ),
        ],
      ),
    );
  }

  Widget _buildReleaseCard(_ReleaseNotes release, {required bool isFirst}) {
    return Container(
      margin: EdgeInsets.only(top: isFirst ? 20 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _cardBorder),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Release header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Text(
                  'v${release.version}',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: _darkBrown,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '· ${release.date}',
                  style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[500]),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _cardBorder),
          // Notes
          ...release.notes.asMap().entries.map((entry) {
            final i = entry.key;
            final note = entry.value;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(note.icon, style: const TextStyle(fontSize: 20)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _buildCategoryBadge(note.category),
                                const SizedBox(width: 6),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              note.text,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                color: _textBody,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < release.notes.length - 1)
                  const Divider(height: 1, indent: 16, endIndent: 16, color: _cardBorder),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCategoryBadge(String category) {
    final Color color;
    switch (category) {
      case 'Nuovo':
        color = const Color(0xFF2E7D32);
        break;
      case 'Miglioramento':
        color = const Color(0xFF1565C0);
        break;
      case 'Fix':
        color = const Color(0xFFC62828);
        break;
      default:
        color = Colors.grey;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Text(
        _s.whatsNewCatLabel(category),
        style: GoogleFonts.poppins(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Text(
        _s.whatsNewEmpty,
        style: GoogleFonts.poppins(color: Colors.grey),
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _cardBorder)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: _dismiss,
          style: ElevatedButton.styleFrom(
            backgroundColor: _primaryColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            elevation: 0,
          ),
          child: Text(
            _s.whatsNewBtnExplore,
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Modelli dati interni
// ─────────────────────────────────────────────────────────────────────────────

class _ReleaseNotes {
  final String version;
  final int buildNumber;
  final String date;
  final List<_Note> notes;

  const _ReleaseNotes({
    required this.version,
    required this.buildNumber,
    required this.date,
    required this.notes,
  });
}

class _Note {
  final String icon;
  final String category; // 'Nuovo' | 'Miglioramento' | 'Fix'
  final String text;

  const _Note(this.icon, this.category, this.text);
}

// ─────────────────────────────────────────────────────────────────────────────
// Helper statico usato dallo splash screen
// ─────────────────────────────────────────────────────────────────────────────

/// Restituisce il build number corrente dell'app (il numero dopo '+').
Future<int> getAppBuildNumber() async {
  final info = await PackageInfo.fromPlatform();
  return int.tryParse(info.buildNumber) ?? 0;
}

/// Restituisce l'ultimo build number già visto dall'utente (0 se mai aperto).
Future<int> getLastSeenBuildNumber() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getInt(_prefKeyLastSeenBuild) ?? 0;
}
