import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiary_app/l10n/strings_en.dart';
import 'package:apiary_app/l10n/strings_it.dart';
import 'package:apiary_app/utils/peso_arnia_serie.dart';
import 'package:apiary_app/widgets/peso_arnia_chart.dart';

Map<String, dynamic> _c(int id, String data, dynamic peso) =>
    {'id': id, 'data': data, 'peso_kg': peso};

PesoArniaSerie _esempio() => PesoArniaSerie.da(
      controlli: [
        _c(5, '2026-09-20', 27.4),
        _c(4, '2026-07-10', '31.20'),
        _c(3, '2026-06-01', '48.60'),
        _c(2, '2026-05-01', null),
        _c(1, '2026-04-01', '30.00'),
      ],
      melari: [
        {
          'id': 9,
          'data_posizionamento': '2026-04-20',
          'data_rimozione': '2026-07-05',
        },
        {'id': 10, 'data_posizionamento': '2025-04-20', 'data_rimozione': null},
      ],
      smielature: [
        {'data': '2026-07-06', 'melari': [9, 77]},
        {'data': '2026-07-07', 'melari': [77]},
      ],
      nutrizioni: [
        {'data': '2026-09-10', 'quantita_kg': '1.50'},
        {'data': '2026-12-01', 'quantita_kg': '2.00'},
      ],
    );

void main() {
  group('PesoArniaSerie', () {
    test('ordina le pesate, salta i controlli senza peso e gli eventi fuori', () {
      final s = _esempio();
      expect(s.punti.map((p) => p.kg), [30, 48.6, 31.2, 27.4]);
      expect(s.eventi.map((e) => e.tipo), [
        TipoEventoPeso.melarioAggiunto,
        TipoEventoPeso.melarioTolto,
        TipoEventoPeso.smielatura,
        TipoEventoPeso.nutrizione,
      ]);
      // Attraversa il cambio dell'ora legale senza perdere giorni.
      expect(s.x(s.punti[1].giorno), 61);
    });

    test('stesso giorno: vale l\'ultimo inserito, offline compreso', () {
      final s = PesoArniaSerie.da(controlli: [
        _c(1, '2026-06-02', 20),
        _c(3, '2026-06-02', 22),
        _c(2, '2026-06-02', 21),
        _c(4, '2026-06-01', 18),
        _c(-1780000000000, '2026-06-01', 17),
        _c(-1780000000500, '2026-06-01', 19),
      ]);
      expect(s.punti.map((p) => p.kg), [19, 22]);
    });

    test('con meno di due giornate pesate non si disegna', () {
      expect(PesoArniaSerie.da(controlli: []).disegnabile, isFalse);
      expect(
          PesoArniaSerie.da(controlli: [
            _c(1, '2026-06-01', 20),
            _c(2, '2026-06-01', 21),
          ]).disegnabile,
          isFalse);
    });

    test('un evento sta nella pesata che lo segue', () {
      final s = _esempio();
      expect(s.eventiPrimaDi(0), isEmpty);
      expect(s.eventiPrimaDi(2).map((e) => e.tipo),
          [TipoEventoPeso.melarioTolto, TipoEventoPeso.smielatura]);
    });
  });

  test('passo dell\'asse tondo', () {
    expect(PesoArniaChart.passoAsse(0), 1);
    expect(PesoArniaChart.passoAsse(21.2), 10);
    expect(PesoArniaChart.passoAsse(0.4), closeTo(0.1, 1e-9));
    expect(PesoArniaChart.passoAsse(4), 1);
  });

  test('testo del punto con differenza ed eventi', () {
    final it = PesoArniaChart(serie: _esempio(), strings: StringsIt());
    expect(it.testoPunto(0), '01/04/2026\n30 kg');
    expect(it.testoPunto(2),
        '10/07/2026\n31,2 kg (-17,4)\n05/07 Melario tolto\n06/07 Smielatura');
    expect(it.testoPunto(3),
        '20/09/2026\n27,4 kg (-3,8)\n10/09 Nutrizione 1,5 kg');
    final en = PesoArniaChart(serie: _esempio(), strings: StringsEn());
    expect(en.testoPunto(1),
        '01/06/2026\n48.6 kg (+18.6)\n20/04 Super added');
  });

  Future<void> monta(WidgetTester t, PesoArniaSerie s) async {
    await t.binding.setSurfaceSize(const Size(360, 420));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          PesoArniaChart(serie: s, strings: StringsIt()),
        ]),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('mostra grafico, date agli estremi e legenda', (t) async {
    await monta(t, _esempio());
    expect(t.takeException(), isNull);
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('01/04/26'), findsOneWidget);
    expect(find.text('20/09/26'), findsOneWidget);
    expect(find.text('Melario tolto'), findsOneWidget);
    expect(find.text('Nutrizione'), findsOneWidget);
  });

  testWidgets('due giorni consecutivi con lo stesso peso', (t) async {
    await monta(
        t,
        PesoArniaSerie.da(controlli: [
          _c(1, '2026-06-01', 20),
          _c(2, '2026-06-02', 20),
        ]));
    expect(t.takeException(), isNull);
    expect(find.text('01/06/26'), findsOneWidget);
    expect(find.text('02/06/26'), findsOneWidget);
    expect(find.text('Smielatura'), findsNothing);
  });

  testWidgets('una sola pesata: nessun grafico', (t) async {
    await monta(t, PesoArniaSerie.da(controlli: [_c(1, '2026-06-01', 20)]));
    expect(find.byType(LineChart), findsNothing);
  });
}
