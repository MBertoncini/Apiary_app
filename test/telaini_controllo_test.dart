import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:apiary_app/utils/telaini_utils.dart';

int _conta(List<String> t, String tipo) => t.where((x) => x == tipo).length;

void main() {
  test('usa telaini_config rispettando le posizioni', () {
    final t = telainiDaControllo({
      'telaini_config': json.encode(['diaframma', 'covata', 'vuoto', 'misto']),
      'telaini_scorte': 9,
      'telaini_covata': 9,
    });
    expect(t.length, 10);
    expect(t.sublist(0, 4), ['diaframma', 'covata', 'vuoto', 'misto']);
  });

  test('una config tutta vuota resta vuota', () {
    final t = telainiDaControllo({
      'telaini_config': json.encode(List.filled(10, 'vuoto')),
      'telaini_scorte': 3,
      'telaini_covata': 4,
    });
    expect(t, List.filled(10, 'vuoto'));
  });

  for (final config in [null, '', '[]', 'non json']) {
    test('config "$config": si parte dai conteggi', () {
      final t = telainiDaControllo({
        'telaini_config': config,
        'telaini_scorte': 3,
        'telaini_covata': 4,
      });
      expect(t.length, 10);
      expect(_conta(t, 'scorte'), 3);
      expect(_conta(t, 'covata'), 4);
    });
  }

  test('senza config ne conteggi: 10 vuoti', () {
    expect(telainiDaControllo({}), List.filled(10, 'vuoto'));
  });

  test('conteggi oltre 10 telai non sforano', () {
    expect(
        telainiDaControllo({'telaini_scorte': 8, 'telaini_covata': 8}).length,
        10);
  });
}
