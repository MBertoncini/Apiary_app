import 'package:flutter_test/flutter_test.dart';

import 'package:apiary_app/models/controllo_arnia.dart';
import 'package:apiary_app/utils/peso_arnia.dart';

void main() {
  group('PesoArnia.parse', () {
    test('vuoto o solo spazi: peso non rilevato', () {
      expect(PesoArnia.parse(null), isNull);
      expect(PesoArnia.parse(''), isNull);
      expect(PesoArnia.parse('   '), isNull);
    });

    test('accetta virgola e punto', () {
      expect(PesoArnia.parse('31,5'), 31.5);
      expect(PesoArnia.parse('31.5'), 31.5);
      expect(PesoArnia.parse(' 42 '), 42.0);
      expect(PesoArnia.parse('0'), 0.0);
      expect(PesoArnia.parse(',5'), 0.5);
      expect(PesoArnia.parse('31,'), 31.0);
    });

    test('arrotonda a due decimali come il server', () {
      expect(PesoArnia.parse('31,256'), 31.26);
      expect(PesoArnia.parse('31.254'), 31.25);
      expect(PesoArnia.parse('9999,994'), 9999.99);
    });

    test('rifiuta negativi, testo e formati ambigui', () {
      for (final t in [
        '-1', '-0,5', 'abc', '31,5kg', '1.234,5', '1,2,3', '.', ',',
        'NaN', 'Infinity', '1e3',
      ]) {
        expect(() => PesoArnia.parse(t), throwsFormatException, reason: t);
      }
    });

    test('rifiuta valori oltre 9999,99 (DecimalField 6,2)', () {
      expect(PesoArnia.parse('9999,99'), 9999.99);
      expect(() => PesoArnia.parse('10000'), throwsFormatException);
      expect(() => PesoArnia.parse('9999,996'), throwsFormatException);
    });
  });

  group('PesoArnia.valido', () {
    test('vuoto e valido, numero valido, il resto no', () {
      expect(PesoArnia.valido(''), isTrue);
      expect(PesoArnia.valido(null), isTrue);
      expect(PesoArnia.valido('28,4'), isTrue);
      expect(PesoArnia.valido('-3'), isFalse);
      expect(PesoArnia.valido('x'), isFalse);
    });
  });

  group('PesoArnia.perCampo', () {
    test('stringa del server, numero della cache, null', () {
      expect(PesoArnia.perCampo('31.20'), '31,2');
      expect(PesoArnia.perCampo('40.00'), '40');
      expect(PesoArnia.perCampo(31.25), '31,25');
      expect(PesoArnia.perCampo(12), '12');
      expect(PesoArnia.perCampo(0.0), '0');
      expect(PesoArnia.perCampo(null), '');
      expect(PesoArnia.perCampo('non numerico'), '');
    });

    test('separatore a scelta e testo che torna allo stesso valore', () {
      expect(PesoArnia.perCampo('31.20', separatore: '.'), '31.2');
      for (final v in ['0.05', '31.20', '9999.99', '100.00']) {
        expect(PesoArnia.parse(PesoArnia.perCampo(v)), double.parse(v));
      }
    });
  });

  group('PesoArnia.perVisualizzazione', () {
    test('differenza positiva (stringhe del server)', () {
      expect(PesoArnia.perVisualizzazione('32.40', '1.20'), '32,4 kg (+1,2)');
      expect(PesoArnia.perVisualizzazione('32.45', '0.05'), '32,45 kg (+0,05)');
    });

    test('differenza negativa', () {
      expect(PesoArnia.perVisualizzazione('30.00', '-2.40'), '30 kg (-2,4)');
      expect(PesoArnia.perVisualizzazione('29.99', '-0.01'), '29,99 kg (-0,01)');
    });

    test('differenza zero, senza segno', () {
      expect(PesoArnia.perVisualizzazione('31.00', '0.00'), '31 kg (0)');
      expect(PesoArnia.perVisualizzazione(31.0, 0), '31 kg (0)');
      // Residui di virgola mobile sotto il centesimo contano come zero.
      expect(PesoArnia.perVisualizzazione(31.0, -0.001), '31 kg (0)');
    });

    test('differenza null o non numerica: solo il peso', () {
      expect(PesoArnia.perVisualizzazione('32.40', null), '32,4 kg');
      expect(PesoArnia.perVisualizzazione('32.40', ''), '32,4 kg');
      expect(PesoArnia.perVisualizzazione('32.40', 'NaN'), '32,4 kg');
    });

    test('peso null: non si mostra nulla, anche con una differenza', () {
      expect(PesoArnia.perVisualizzazione(null, null), isNull);
      expect(PesoArnia.perVisualizzazione(null, '1.20'), isNull);
      expect(PesoArnia.perVisualizzazione('', null), isNull);
      expect(PesoArnia.perVisualizzazione('non numerico', '1.00'), isNull);
    });

    test('numeri della cache SQLite e separatore inglese', () {
      expect(PesoArnia.perVisualizzazione(32.4, 1.2), '32,4 kg (+1,2)');
      expect(PesoArnia.perVisualizzazione(32.4, -1.2, separatore: '.'),
          '32.4 kg (-1.2)');
      expect(PesoArnia.perVisualizzazione(0.0, null), '0 kg');
    });
  });

  group('ControlloArnia (elenco della colonia)', () {
    Map<String, dynamic> json(Object? peso, Object? diff) => {
          'id': 1, 'data': '2026-11-20', 'utente': 1,
          'utente_username': 'prova', 'telaini_scorte': 3,
          'telaini_covata': 4, 'peso_kg': peso, 'peso_differenza_kg': diff,
        };

    test('legge peso e differenza dal server e dalla cache', () {
      final server = ControlloArnia.fromJson(json('32.40', '-1.20'));
      expect(server.pesoKg, 32.4);
      expect(server.pesoDifferenzaKg, -1.2);
      expect(
          PesoArnia.perVisualizzazione(server.pesoKg, server.pesoDifferenzaKg),
          '32,4 kg (-1,2)');

      final cache = ControlloArnia.fromJson(json(30.0, 0.0));
      expect(PesoArnia.perVisualizzazione(cache.pesoKg, cache.pesoDifferenzaKg),
          '30 kg (0)');
    });

    test('senza peso (anche campi assenti di un server vecchio)', () {
      final senza = ControlloArnia.fromJson(json(null, null));
      expect(senza.pesoKg, isNull);
      expect(senza.pesoDifferenzaKg, isNull);
      final vecchio = ControlloArnia.fromJson(
          json(null, null)..remove('peso_kg')..remove('peso_differenza_kg'));
      expect(PesoArnia.perVisualizzazione(
              vecchio.pesoKg, vecchio.pesoDifferenzaKg),
          isNull);
    });
  });

  group('PesoArnia.kg', () {
    test('stringa, numero, null, testo non numerico', () {
      expect(PesoArnia.kg('1.20'), 1.2);
      expect(PesoArnia.kg('-2.40'), -2.4);
      expect(PesoArnia.kg(3), 3.0);
      expect(PesoArnia.kg(null), isNull);
      expect(PesoArnia.kg('x'), isNull);
      expect(PesoArnia.kg('Infinity'), isNull);
    });
  });
}
