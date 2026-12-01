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
  /// testo per il campo, senza zeri finali ("31.20" -> "31,2").
  static String perCampo(dynamic valore, {String separatore = ','}) {
    if (valore == null) return '';
    final double? kg =
        valore is num ? valore.toDouble() : double.tryParse(valore.toString());
    if (kg == null) return '';
    var testo = kg.toStringAsFixed(2);
    testo = testo.replaceFirst(RegExp(r'0+$'), '');
    testo = testo.replaceFirst(RegExp(r'\.$'), '');
    return testo.replaceAll('.', separatore);
  }
}
