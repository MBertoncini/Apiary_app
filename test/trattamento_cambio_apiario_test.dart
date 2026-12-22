// Cambio rapido di apiario nel form trattamenti: la risposta lenta del primo
// apiario non deve sostituire le arnie del secondo.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apiary_app/screens/apiario/widgets/apiario_map_widget.dart';
import 'package:apiary_app/screens/trattamento/trattamento_form_screen.dart';
import 'package:apiary_app/services/api_service.dart';
import 'package:apiary_app/services/auth_service.dart';
import 'package:apiary_app/services/language_service.dart';
import 'package:apiary_app/services/storage_service.dart';

void main() {
  testWidgets('restano le arnie dell\'apiario scelto per ultimo',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final attese = {'1': Completer<void>(), '2': Completer<void>()};
    http.Response ok(Object o) => http.Response(json.encode(o), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});

    final client = MockClient((req) async {
      final apiario = req.url.queryParameters['apiario'];
      if (req.url.path.endsWith('/arnie/') && apiario != null) {
        await attese[apiario]!.future;
        final id = int.parse(apiario);
        return ok([
          {'id': id * 100, 'numero': id, 'apiario': id, 'attiva': true}
        ]);
      }
      if (req.url.path.endsWith('/apiari/')) {
        return ok([
          {'id': 1, 'nome': 'Primo'},
          {'id': 2, 'nome': 'Secondo'},
        ]);
      }
      return ok([]);
    });

    Future<void> passi() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await http.runWithClient(() async {
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthService()),
          ChangeNotifierProvider(create: (_) => LanguageService()),
          Provider(create: (_) => StorageService()),
          Provider(
              create: (c) => ApiService(c.read<AuthService>())),
        ],
        child: const MaterialApp(home: TrattamentoFormScreen()),
      ));
      await passi();

      Future<void> scegli(String nome) async {
        await tester.tap(find.byType(DropdownButtonFormField<int>).first);
        await passi();
        await tester.tap(find.text(nome).last);
        await passi();
      }

      await tester.tap(find.byIcon(Icons.select_all));
      await passi();
      await scegli('Primo');
      await tester.tap(find.byIcon(Icons.edit).first);
      await passi();
      await scegli('Secondo');

      List<dynamic> arnieMostrate() => tester
          .widget<ApiarioMapWidget>(find.byType(ApiarioMapWidget))
          .arnie
          .map((a) => a['id'])
          .toList();

      // La risposta in ritardo del primo apiario viene ignorata, e il secondo
      // resta in caricamento.
      attese['1']!.complete();
      await passi();
      expect(find.byType(ApiarioMapWidget), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      attese['2']!.complete();
      await passi();
      expect(arnieMostrate(), [200]);
    }, () => client);
  });
}
