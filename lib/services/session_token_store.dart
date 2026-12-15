// File: lib/services/session_token_store.dart
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';

/// Token di sessione salvati su disco, condivisi tra l'app in primo piano
/// (AuthService) e il sync in background.
///
/// Il server ruota il refresh token a ogni rinnovo e mette in blacklist quello
/// usato: chi rinnova deve salvare la coppia nuova qui, e chi sta per rinnovare
/// deve prima rileggere da qui il refresh token piu' recente.
///
/// Il servizio in background gira in un altro isolate e ogni isolate ha la sua
/// copia in memoria di SharedPreferences: per vedere i token scritti
/// dall'altro serve `reload()` prima di leggere.
class SessionTokenStore {
  SessionTokenStore._();

  /// Rilegge da disco access e refresh token salvati.
  static Future<StoredSessionTokens> read() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await prefs.reload();
    } catch (e) {
      debugPrint('SessionTokenStore: reload non riuscito: $e');
    }
    return StoredSessionTokens(
      access: prefs.getString(AppConstants.tokenKey),
      refresh: prefs.getString(AppConstants.refreshTokenKey),
    );
  }

  /// Salva i token ottenuti da un rinnovo. [refresh] null lascia quello salvato.
  static Future<void> save({required String access, String? refresh}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.tokenKey, access);
    if (refresh != null) {
      await prefs.setString(AppConstants.refreshTokenKey, refresh);
    }
  }
}

class StoredSessionTokens {
  final String? access;
  final String? refresh;

  const StoredSessionTokens({this.access, this.refresh});
}
