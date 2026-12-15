// Rinnovo del token con refresh token ruotato dal server
// (ROTATE_REFRESH_TOKENS + BLACKLIST_AFTER_ROTATION): il sync in background e
// l'app in primo piano devono restare allineati sullo stesso storage.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apiary_app/constants/api_constants.dart';
import 'package:apiary_app/constants/app_constants.dart';
import 'package:apiary_app/services/api_service.dart';
import 'package:apiary_app/services/auth_service.dart';

const _arnieUrl = '${ApiConstants.baseUrl}${ApiConstants.apiPrefix}/arnie/';

/// Server finto: GET protetti validi solo con [validAccess], refresh token
/// ruotati e messi in blacklist dopo l'uso come fa simplejwt.
class _FakeServer {
  _FakeServer({required this.validAccess, required this.validRefresh});

  String validAccess;
  String validRefresh;
  int _n = 0;

  final List<String> refreshBodies = [];
  final List<String?> authHeaders = [];

  /// Se impostato, chiamato quando arriva un refresh prima di rispondere
  /// (per simulare l'altro processo che agisce nello stesso momento).
  Future<void> Function()? onRefresh;

  /// Se true, il refresh fallisce per errore di rete.
  bool refreshNetworkError = false;

  Future<http.Response> handle(http.Request req) async {
    if (req.url.toString() == ApiConstants.tokenRefreshUrl) {
      final refresh = Uri.splitQueryString(req.body)['refresh'] ?? '';
      refreshBodies.add(refresh);
      if (refreshNetworkError) {
        throw http.ClientException('rete assente');
      }
      if (onRefresh != null) await onRefresh!();
      if (refresh != validRefresh) {
        return http.Response(
            json.encode({'detail': 'Token is blacklisted'}), 401);
      }
      _n++;
      validAccess = 'A-srv$_n';
      validRefresh = 'R-srv$_n';
      return http.Response(
          json.encode({'access': validAccess, 'refresh': validRefresh}), 200);
    }
    authHeaders.add(req.headers['Authorization']);
    if (req.headers['Authorization'] != 'Bearer $validAccess') {
      return http.Response(json.encode({'detail': 'token scaduto'}), 401);
    }
    if (req.url.toString() == ApiConstants.userProfileUrl) {
      return http.Response(
          json.encode({'id': 1, 'username': 'prova', 'email': 'p@x.it'}), 200);
    }
    return http.Response('[]', 200);
  }
}

Future<Map<String, String?>> _stored() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return {
    'access': prefs.getString(AppConstants.tokenKey),
    'refresh': prefs.getString(AppConstants.refreshTokenKey),
  };
}

Future<void> _setStored(String? access, String? refresh) async {
  final prefs = await SharedPreferences.getInstance();
  if (access == null) {
    await prefs.remove(AppConstants.tokenKey);
  } else {
    await prefs.setString(AppConstants.tokenKey, access);
  }
  if (refresh == null) {
    await prefs.remove(AppConstants.refreshTokenKey);
  } else {
    await prefs.setString(AppConstants.refreshTokenKey, refresh);
  }
}

Future<T> _withServer<T>(_FakeServer server, Future<T> Function() body) {
  return http.runWithClient(body, () => MockClient(server.handle));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthService.rotationWait = Duration.zero;
  });

  group('sync in background (ApiService.fromToken)', () {
    test('il refresh salva nello storage access e refresh token nuovi',
        () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R1');

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        expect(await api.get('arnie/'), isEmpty);
      });

      expect(server.refreshBodies, ['R1']);
      expect(server.authHeaders, ['Bearer A-old', 'Bearer A-srv1']);
      expect(await _stored(), {'access': 'A-srv1', 'refresh': 'R-srv1'});
    });

    test('usa il refresh token ruotato nel frattempo dall\'app', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R2');

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        // L'app in primo piano ruota R1 -> R2 dopo che il sync ha letto i token.
        await _setStored('A-fg', 'R2');
        await api.get('arnie/');
      });

      expect(server.refreshBodies, ['R2']);
      expect(await _stored(), {'access': 'A-srv1', 'refresh': 'R-srv1'});
    });

    test('401 concorrente: adotta i token appena salvati dall\'app', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R1');
      // Mentre il refresh del sync e' in viaggio, l'app rinnova R1 per prima.
      server.onRefresh = () async {
        server.onRefresh = null;
        server.validRefresh = 'R-fg';
        server.validAccess = 'A-fg';
        await _setStored('A-fg', 'R-fg');
      };

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        expect(await api.get('arnie/'), isEmpty);
      });

      expect(server.refreshBodies, ['R1']);
      expect(server.authHeaders.last, 'Bearer A-fg');
      expect(await _stored(), {'access': 'A-fg', 'refresh': 'R-fg'});
    });

    test('refresh rifiutato (401): errore, ma la sessione salvata resta',
        () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R-altro');

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        await expectLater(api.get('arnie/'), throwsA(isA<Exception>()));
      });

      expect(server.refreshBodies, ['R1']);
      expect(await _stored(), {'access': 'A-old', 'refresh': 'R1'});
    });

    test('errore di rete sul refresh: token in memoria e storage intatti',
        () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R1')
        ..refreshNetworkError = true;

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        await expectLater(api.get('arnie/'), throwsA(isA<Exception>()));
        // La rete torna: la richiesta successiva riparte dal token di prima.
        server.refreshNetworkError = false;
        await api.get('arnie/');
      });

      expect(server.authHeaders, ['Bearer A-old', 'Bearer A-old', 'Bearer A-srv1']);
      expect(await _stored(), {'access': 'A-srv1', 'refresh': 'R-srv1'});
    });

    test('senza refresh token salvato: nessun crash e nessuna chiamata',
        () async {
      SharedPreferences.setMockInitialValues({});
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R1');

      await _withServer(server, () async {
        final api = ApiService.fromToken(null);
        await expectLater(api.get('arnie/'), throwsA(isA<Exception>()));
      });

      expect(server.refreshBodies, isEmpty);
      expect(await _stored(), {'access': null, 'refresh': null});
    });

    test('logout dell\'app durante il refresh: i token non tornano', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R1');
      server.onRefresh = () => _setStored(null, null);

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        await expectLater(api.get('arnie/'), throwsA(isA<Exception>()));
      });

      expect(await _stored(), {'access': null, 'refresh': null});
    });

    test('richieste parallele fanno un solo refresh', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A-old',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A-x', validRefresh: 'R1');

      await _withServer(server, () async {
        final api = ApiService.fromToken('A-old');
        await Future.wait([api.get('arnie/'), api.get('arnie/')]);
      });

      expect(server.refreshBodies, ['R1']);
      expect(await _stored(), {'access': 'A-srv1', 'refresh': 'R-srv1'});
    });
  });

  group('app in primo piano (AuthService)', () {
    Future<AuthService> login(_FakeServer server) async {
      final auth = AuthService();
      await auth.checkAuth();
      expect(auth.isAuthenticated, isTrue);
      return auth;
    }

    test('dopo un refresh del sync usa il refresh token salvato', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A0',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A0', validRefresh: 'R1');

      await _withServer(server, () async {
        final auth = await login(server);
        expect(auth.refreshTokenValue, 'R1');

        // Il sync in background rinnova: R1 in blacklist, R-srv1 salvato.
        expect(await ApiService.fromToken('scaduto').get(_arnieUrl), isEmpty);
        expect(await _stored(), {'access': 'A-srv1', 'refresh': 'R-srv1'});

        expect(await auth.refreshToken(), isTrue);
        expect(auth.isAuthenticated, isTrue);
        expect(auth.refreshTokenValue, 'R-srv2');
      });

      expect(server.refreshBodies, ['R1', 'R-srv1']);
      expect(await _stored(), {'access': 'A-srv2', 'refresh': 'R-srv2'});
    });

    test('401 per refresh concorrente col sync: riprova, niente logout',
        () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A0',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A0', validRefresh: 'R1');

      await _withServer(server, () async {
        final auth = await login(server);
        // Il sync rinnova R1 un attimo prima dell'app e salva la coppia nuova.
        server.onRefresh = () async {
          server.onRefresh = null;
          server.validRefresh = 'R-bg';
          server.validAccess = 'A-bg';
          await _setStored('A-bg', 'R-bg');
        };

        expect(await auth.refreshToken(), isTrue);
        expect(auth.isAuthenticated, isTrue);
      });

      expect(server.refreshBodies, ['R1', 'R-bg']);
      expect(await _stored(), {'access': 'A-srv1', 'refresh': 'R-srv1'});
    });

    test('refresh token davvero rifiutato: logout come prima', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.tokenKey: 'A0',
        AppConstants.refreshTokenKey: 'R1',
      });
      final server = _FakeServer(validAccess: 'A0', validRefresh: 'R1');

      await _withServer(server, () async {
        final auth = await login(server);
        server.validRefresh = 'R-revocato';

        expect(await auth.refreshToken(), isFalse);
        expect(auth.isAuthenticated, isFalse);
      });

      expect(server.refreshBodies, ['R1']);
      expect(await _stored(), {'access': null, 'refresh': null});
    });
  });
}
