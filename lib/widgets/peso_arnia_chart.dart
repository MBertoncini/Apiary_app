import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/theme_constants.dart';
import '../l10n/app_strings.dart';
import '../utils/peso_arnia.dart';
import '../utils/peso_arnia_serie.dart';

/// Andamento del peso di un'arnia, con melari, smielature e nutrizioni
/// segnati da linee verticali. Toccando un punto si leggono peso, differenza
/// ed eventi avvenuti dalla pesata precedente.
class PesoArniaChart extends StatelessWidget {
  final PesoArniaSerie serie;
  final AppStrings strings;

  const PesoArniaChart({Key? key, required this.serie, required this.strings})
      : super(key: key);

  static const _coloreLinea = ThemeConstants.secondaryColor;

  static const _colori = {
    TipoEventoPeso.melarioAggiunto: Color(0xFF2A78D6),
    TipoEventoPeso.melarioTolto: Color(0xFFEB6834),
    TipoEventoPeso.smielatura: Color(0xFF4A3AA7),
    TipoEventoPeso.nutrizione: Color(0xFF1BAF7A),
  };

  // Tratteggi diversi: il tipo non e' affidato al solo colore.
  static const _tratteggi = {
    TipoEventoPeso.melarioAggiunto: [8, 3],
    TipoEventoPeso.melarioTolto: [4, 4],
    TipoEventoPeso.smielatura: [12, 3, 2, 3],
    TipoEventoPeso.nutrizione: [2, 3],
  };

  String _nome(TipoEventoPeso tipo) {
    switch (tipo) {
      case TipoEventoPeso.melarioAggiunto:
        return strings.pesoGraficoMelarioAggiunto;
      case TipoEventoPeso.melarioTolto:
        return strings.pesoGraficoMelarioTolto;
      case TipoEventoPeso.smielatura:
        return strings.pesoGraficoSmielatura;
      case TipoEventoPeso.nutrizione:
        return strings.pesoGraficoNutrizione;
    }
  }

  String _kg(double kg) => PesoArnia.perCampo(kg,
      separatore: strings.controlloPesoSeparatoreDecimale);

  /// Passo "tondo" dell'asse dei kg che lascia al massimo cinque intervalli.
  static double passoAsse(double ampiezza) {
    if (ampiezza <= 0) return 1;
    final grezzo = ampiezza / 4;
    final base =
        math.pow(10, (math.log(grezzo) / math.ln10).floor()).toDouble();
    for (final m in const [1, 2, 5]) {
      if (grezzo <= base * m) return base * m;
    }
    return base * 10;
  }

  @override
  Widget build(BuildContext context) {
    if (!serie.disegnabile) return const SizedBox.shrink();
    final tipi = TipoEventoPeso.values
        .where((t) => serie.eventi.any((e) => e.tipo == t))
        .toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings.pesoGraficoTitolo,
                style: ThemeConstants.subheadingStyle),
            const SizedBox(height: 16),
            SizedBox(height: 200, child: _grafico()),
            if (tipi.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [for (final t in tipi) _voceLegenda(t)],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              strings.pesoGraficoAiuto,
              style: const TextStyle(
                  fontSize: 12, color: ThemeConstants.textSecondaryColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _voceLegenda(TipoEventoPeso tipo) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(26, 2),
          painter: _TrattoPainter(_colori[tipo]!, _tratteggi[tipo]!),
        ),
        const SizedBox(width: 6),
        Text(_nome(tipo),
            style: const TextStyle(
                fontSize: 12, color: ThemeConstants.textSecondaryColor)),
      ],
    );
  }

  Widget _grafico() {
    final punti = serie.punti;
    final valori = punti.map((p) => p.kg);
    final minimo = valori.reduce(math.min);
    final massimo = valori.reduce(math.max);
    final passo = passoAsse(massimo - minimo);
    var minY = (minimo / passo).floor() * passo;
    var maxY = (massimo / passo).ceil() * passo;
    if (minY == maxY) {
      minY -= passo;
      maxY += passo;
    }
    final ampiezzaX = serie.x(punti.last.giorno);
    // Etichette a inizio, meta' e fine. Su pochi giorni la meta' si mostra
    // solo se cade su un giorno intero.
    final conMeta = ampiezzaX > 10 || ampiezzaX % 2 == 0;
    const stileAsse =
        TextStyle(fontSize: 11, color: ThemeConstants.textSecondaryColor);

    return LineChart(LineChartData(
      minX: 0,
      maxX: ampiezzaX,
      minY: minY,
      maxY: maxY,
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        horizontalInterval: passo,
        getDrawingHorizontalLine: (_) =>
            const FlLine(color: ThemeConstants.dividerColor, strokeWidth: 0.6),
      ),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 44,
            interval: passo,
            getTitlesWidget: (v, meta) => SideTitleWidget(
              axisSide: meta.axisSide,
              child: Text(_kg(v), style: stileAsse),
            ),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 28,
            interval: conMeta ? ampiezzaX / 2 : ampiezzaX,
            getTitlesWidget: (v, meta) => SideTitleWidget(
              axisSide: meta.axisSide,
              fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
              child: Text(
                DateFormat('dd/MM/yy').format(
                    punti.first.giorno.add(Duration(days: v.round()))),
                style: stileAsse,
              ),
            ),
          ),
        ),
      ),
      extraLinesData: ExtraLinesData(
        extraLinesOnTop: false,
        verticalLines: [
          for (final e in serie.eventi)
            VerticalLine(
              x: serie.x(e.giorno),
              color: _colori[e.tipo]!,
              strokeWidth: 1.5,
              dashArray: _tratteggi[e.tipo],
            ),
        ],
      ),
      lineTouchData: LineTouchData(
        touchSpotThreshold: 24,
        getTouchedSpotIndicator: (_, indici) => [
          for (final _ in indici)
            TouchedSpotIndicatorData(
              const FlLine(
                  color: ThemeConstants.textSecondaryColor, strokeWidth: 1),
              FlDotData(
                getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                  radius: 6,
                  color: _coloreLinea,
                  strokeWidth: 2,
                  strokeColor: ThemeConstants.cardColor,
                ),
              ),
            ),
        ],
        touchTooltipData: LineTouchTooltipData(
          tooltipBgColor: ThemeConstants.textPrimaryColor,
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          maxContentWidth: 220,
          getTooltipItems: (spots) => [
            for (final s in spots)
              LineTooltipItem(
                testoPunto(s.spotIndex),
                const TextStyle(color: Colors.white, fontSize: 12),
              ),
          ],
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: [for (final p in punti) FlSpot(serie.x(p.giorno), p.kg)],
          barWidth: 2,
          color: _coloreLinea,
          dotData: FlDotData(
            show: true,
            getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
              radius: 4,
              color: _coloreLinea,
              strokeWidth: 2,
              strokeColor: ThemeConstants.cardColor,
            ),
          ),
        ),
      ],
    ));
  }

  /// Testo mostrato toccando il punto [indice].
  @visibleForTesting
  String testoPunto(int indice) {
    final p = serie.punti[indice];
    final peso = PesoArnia.perVisualizzazione(p.kg, serie.differenza(indice),
        separatore: strings.controlloPesoSeparatoreDecimale);
    return [
      DateFormat('dd/MM/yyyy').format(p.giorno),
      peso!,
      for (final e in serie.eventiPrimaDi(indice))
        '${DateFormat('dd/MM').format(e.giorno)} ${_nome(e.tipo)}'
            '${e.kg == null ? '' : ' ${_kg(e.kg!)} kg'}',
    ].join('\n');
  }
}

class _TrattoPainter extends CustomPainter {
  final Color colore;
  final List<int> tratteggio;

  const _TrattoPainter(this.colore, this.tratteggio);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = colore
      ..strokeWidth = 2;
    var x = 0.0;
    for (var i = 0; x < size.width; i++) {
      final fine =
          math.min(x + tratteggio[i % tratteggio.length], size.width);
      if (i.isEven) {
        canvas.drawLine(Offset(x, size.height / 2),
            Offset(fine, size.height / 2), paint);
      }
      x = fine;
    }
  }

  @override
  bool shouldRepaint(_TrattoPainter old) =>
      old.colore != colore || old.tratteggio != tratteggio;
}
