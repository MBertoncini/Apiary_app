/// Peso dell'arnia nel controllo: campo facoltativo, in kg.
///
/// Sul server e' `ControlloArnia.peso_kg`, DecimalField(max_digits=6,
/// decimal_places=2, >= 0): il valore va da 0 a 9999.99 con al massimo due
/// decimali. Il server lo restituisce come stringa ("31.20"), la cache SQLite
/// come numero.
class PesoArnia {
  PesoArnia._();

  static const double massimo = 9999.99;

  // Solo cifre con un separatore decimale facoltativo (virgola o punto).
  // Esclude segno, esponente, "NaN" e "Infinity" che double.tryParse accetta.
  static final RegExp _formato = RegExp(r'^(\d+([.,]\d*)?|[.,]\d+)$');

  /// Vero se [testo] e' vuoto oppure un peso valido.
  static bool valido(String? testo) {
    try {
      parse(testo);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// Testo del campo -> kg arrotondati a due decimali.
  ///
  /// Vuoto -> null (peso non rilevato). Accetta virgola e punto. Lancia
  /// [FormatException] se il testo non e' un numero >= 0 e <= [massimo].
  static double? parse(String? testo) {
    final t = (testo ?? '').trim().replaceAll(' ', '');
    if (t.isEmpty) return null;
    if (!_formato.hasMatch(t)) {
      throw FormatException('Peso non valido', testo);
    }
    final valore = double.parse(t.replaceAll(',', '.'));
    final arrotondato = (valore * 100).round() / 100;
    if (arrotondato > massimo) {
      throw FormatException('Peso oltre il massimo', testo);
    }
    return arrotondato;
  }

  /// Valore del controllo (stringa del server, numero della cache o null) ->
  /// kg, oppure null se manca o non e' un numero.
  static double? kg(dynamic valore) {
    if (valore == null) return null;
    final double? kg =
        valore is num ? valore.toDouble() : double.tryParse(valore.toString());
    if (kg == null || !kg.isFinite) return null;
    return kg;
  }

  /// Valore del controllo (stringa del server, numero della cache o null) ->
  /// testo per il campo, senza zeri finali ("31.20" -> "31,2").
  static String perCampo(dynamic valore, {String separatore = ','}) {
    final valoreKg = kg(valore);
    if (valoreKg == null) return '';
    var testo = valoreKg.toStringAsFixed(2);
    testo = testo.replaceFirst(RegExp(r'0+$'), '');
    testo = testo.replaceFirst(RegExp(r'\.$'), '');
    return testo.replaceAll('.', separatore);
  }

  /// Peso e differenza dal controllo precedente per elenchi e dettagli:
  /// "32,4 kg (+1,2)", "30 kg (-2,4)", "31 kg (0)", oppure "32,4 kg" se il
  /// server non ha una differenza (`peso_differenza_kg` null: primo peso
  /// dell'arnia o controllo modificato offline).
  ///
  /// Restituisce null se il controllo non ha un peso: in quel caso non si
  /// mostra nulla.
  static String? perVisualizzazione(
    dynamic peso,
    dynamic differenza, {
    String separatore = ',',
  }) {
    if (kg(peso) == null) return null;
    final testo = '${perCampo(peso, separatore: separatore)} kg';
    final diff = kg(differenza);
    if (diff == null) return testo;
    final centesimi = (diff * 100).round();
    if (centesimi == 0) return '$testo (0)';
    final segno = centesimi > 0 ? '+' : '-';
    final valore = perCampo(centesimi.abs() / 100, separatore: separatore);
    return '$testo ($segno$valore)';
  }
}
