import 'package:flutter_test/flutter_test.dart';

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
}
