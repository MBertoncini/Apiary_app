import 'peso_arnia.dart';

/// Un punto del grafico del peso: l'ultima pesata di un giorno.
class PuntoPeso {
  final DateTime giorno;
  final double kg;

  const PuntoPeso(this.giorno, this.kg);
}

/// Eventi che cambiano il peso dell'arnia senza dipendere dalle api.
enum TipoEventoPeso { melarioAggiunto, melarioTolto, smielatura, nutrizione }

class EventoPeso {
  final DateTime giorno;
  final TipoEventoPeso tipo;

  /// Quantita' somministrata, solo per le nutrizioni.
  final double? kg;

  const EventoPeso(this.giorno, this.tipo, {this.kg});
}

/// Dati del grafico del peso di un'arnia, ricavati da controlli, melari,
/// smielature e nutrizioni cosi' come arrivano da server e cache.
class PesoArniaSerie {
  /// Pesate in ordine di data, una per giorno.
  final List<PuntoPeso> punti;

  /// Eventi in ordine di data, dal primo all'ultimo giorno pesato.
  final List<EventoPeso> eventi;

  const PesoArniaSerie._(this.punti, this.eventi);

  /// Con una sola giornata pesata non c'e' un andamento da mostrare.
  bool get disegnabile => punti.length >= 2;

  /// A parita' di giorno vale il controllo inserito per ultimo, come sul
  /// server: id piu' alto, o id negativo se non e' ancora sincronizzato.
  /// [melari] sono quelli dell'arnia; di [smielature] contano solo quelle
  /// collegate a uno di questi melari.
  factory PesoArniaSerie.da({
    required List<dynamic> controlli,
    List<dynamic> melari = const [],
    List<dynamic> smielature = const [],
    List<dynamic> nutrizioni = const [],
  }) {
    final perGiorno = <DateTime, double>{};
    final inOrdine = [...controlli]
      ..sort((a, b) => _ordine(b['id']).compareTo(_ordine(a['id'])));
    for (final c in inOrdine) {
      final giorno = _giorno(c['data']);
      final kg = PesoArnia.kg(c['peso_kg']);
      if (giorno == null || kg == null) continue;
      perGiorno.putIfAbsent(giorno, () => kg);
    }
    final punti = [
      for (final e in perGiorno.entries) PuntoPeso(e.key, e.value),
    ]..sort((a, b) => a.giorno.compareTo(b.giorno));
    if (punti.length < 2) return PesoArniaSerie._(punti, const []);

    final eventi = <EventoPeso>[];
    void aggiungi(dynamic data, TipoEventoPeso tipo, {double? kg}) {
      final giorno = _giorno(data);
      if (giorno == null ||
          giorno.isBefore(punti.first.giorno) ||
          giorno.isAfter(punti.last.giorno)) {
        return;
      }
      eventi.add(EventoPeso(giorno, tipo, kg: kg));
    }

    final idMelari = <dynamic>{};
    for (final m in melari) {
      idMelari.add(m['id']);
      aggiungi(m['data_posizionamento'], TipoEventoPeso.melarioAggiunto);
      aggiungi(m['data_rimozione'], TipoEventoPeso.melarioTolto);
    }
    for (final s in smielature) {
      final collegati = s['melari'];
      if (collegati is List && collegati.any(idMelari.contains)) {
        aggiungi(s['data'], TipoEventoPeso.smielatura);
      }
    }
    for (final n in nutrizioni) {
      aggiungi(n['data'], TipoEventoPeso.nutrizione,
          kg: PesoArnia.kg(n['quantita_kg']));
    }
    eventi.sort((a, b) => a.giorno.compareTo(b.giorno));
    return PesoArniaSerie._(punti, eventi);
  }

  /// Giorni dalla prima pesata: e' la x del grafico, cosi' le distanze tra i
  /// punti rispettano il tempo trascorso.
  double x(DateTime giorno) =>
      giorno.difference(punti.first.giorno).inDays.toDouble();

  /// Differenza dalla pesata precedente, null per la prima.
  double? differenza(int indice) =>
      indice == 0 ? null : punti[indice].kg - punti[indice - 1].kg;

  /// Eventi dopo la pesata precedente e fino a quella di [indice] compresa.
  List<EventoPeso> eventiPrimaDi(int indice) {
    final fine = punti[indice].giorno;
    return eventi.where((e) {
      if (e.giorno.isAfter(fine)) return false;
      return indice == 0
          ? e.giorno == fine
          : e.giorno.isAfter(punti[indice - 1].giorno);
    }).toList();
  }

  // Gli id locali sono i millisecondi cambiati di segno: in valore assoluto
  // superano quelli del server e crescono con l'ora di inserimento.
  static num _ordine(dynamic id) => id is num ? id.abs() : 0;

  // UTC: con l'ora legale un giorno locale puo' durare 23 ore e
  // `inDays` ne perderebbe uno.
  static DateTime? _giorno(dynamic data) {
    final d = DateTime.tryParse(data?.toString() ?? '');
    return d == null ? null : DateTime.utc(d.year, d.month, d.day);
  }
}
