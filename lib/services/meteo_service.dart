import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Dati meteo attuali da Open-Meteo.
/// Solo temperatura, codice e ora sono obbligatori: gli altri valori possono
/// mancare (null) senza far scartare l'intera risposta.
class CurrentWeatherData {
  final double temperature;
  final double? apparentTemperature;
  final double? humidity;
  final double? windSpeed;
  final double? precipitation;
  final double? pressure;
  final int weatherCode;
  final DateTime time;
  final bool isDay;

  CurrentWeatherData({
    required this.temperature,
    this.apparentTemperature,
    this.humidity,
    this.windSpeed,
    this.precipitation,
    this.pressure,
    required this.weatherCode,
    required this.time,
    required this.isDay,
  });
}

/// Previsione per un singolo giorno
class DailyForecast {
  final DateTime date;
  final int weatherCode;
  final double tempMax;
  final double tempMin;
  final double precipitationSum;

  DailyForecast({
    required this.date,
    required this.weatherCode,
    required this.tempMax,
    required this.tempMin,
    required this.precipitationSum,
  });
}

/// Risposta completa dal servizio meteo
class MeteoData {
  final CurrentWeatherData current;
  final List<DailyForecast> daily;

  /// Quando la risposta e' stata scaricata.
  final DateTime fetchedAt;

  /// True se Open-Meteo non ha risposto e questi sono gli ultimi dati in
  /// cache: la UI lo segnala invece di mostrare un errore.
  final bool stale;

  MeteoData({
    required this.current,
    required this.daily,
    DateTime? fetchedAt,
    this.stale = false,
  }) : fetchedAt = fetchedAt ?? DateTime.now();

  MeteoData asStale() => MeteoData(
        current: current,
        daily: daily,
        fetchedAt: fetchedAt,
        stale: true,
      );
}

/// Servizio meteo basato su Open-Meteo (gratuito, no API key)
class MeteoService {
  static const String _baseUrl = 'https://api.open-meteo.com/v1/forecast';

  /// Attesa massima per la risposta di Open-Meteo.
  static const Duration requestTimeout = Duration(seconds: 15);

  /// Entro questo tempo si riusano i dati gia' scaricati senza chiamare la
  /// rete: passare da Live a Storico e ritorno non rifa' la richiesta.
  static const Duration cacheFresh = Duration(minutes: 15);

  /// Se Open-Meteo non risponde si mostrano dati in cache fino a questa eta'.
  static const Duration cacheMaxAge = Duration(hours: 24);

  // Cache in memoria condivisa tra le istanze (il widget ne crea una nuova
  // a ogni apertura della scheda), chiave = coordinate arrotondate.
  static final Map<String, MeteoData> _cache = {};

  final http.Client? _client;
  final Duration _retryDelay;
  final DateTime Function() _now;

  MeteoService({
    http.Client? client,
    Duration retryDelay = const Duration(seconds: 3),
    DateTime Function()? now,
  })  : _client = client,
        _retryDelay = retryDelay,
        _now = now ?? DateTime.now;

  @visibleForTesting
  static void clearCache() => _cache.clear();

  static String _cacheKey(double lat, double lon) =>
      '${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)}';

  /// Meteo attuale e previsioni a 7 giorni.
  ///
  /// Ordine: cache recente (meno di [cacheFresh]); poi Open-Meteo, con al
  /// massimo un secondo tentativo dopo [_retryDelay] su errore 5xx o di rete
  /// (non su 429 ne' dopo un timeout); se fallisce, la cache fino a
  /// [cacheMaxAge] marcata `stale`; altrimenti null.
  Future<MeteoData?> fetchMeteo(double latitude, double longitude) async {
    final key = _cacheKey(latitude, longitude);
    final cached = _cache[key];
    if (cached != null && _now().difference(cached.fetchedAt) < cacheFresh) {
      return cached;
    }

    final fresh = await _download(latitude, longitude);
    if (fresh != null) {
      _cache[key] = fresh;
      return fresh;
    }
    if (cached != null && _now().difference(cached.fetchedAt) < cacheMaxAge) {
      return cached.asStale();
    }
    return null;
  }

  Future<MeteoData?> _download(double latitude, double longitude) async {
    final uri = Uri.parse(_baseUrl).replace(queryParameters: {
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
      'current': [
        'temperature_2m',
        'apparent_temperature',
        'relative_humidity_2m',
        'wind_speed_10m',
        'precipitation',
        'weather_code',
        'surface_pressure',
        'is_day',
      ].join(','),
      'daily': [
        'weather_code',
        'temperature_2m_max',
        'temperature_2m_min',
        'precipitation_sum',
      ].join(','),
      'forecast_days': '7',
      'timezone': 'auto',
    });

    for (var tentativo = 1; tentativo <= 2; tentativo++) {
      bool riprova;
      try {
        final client = _client;
        final request = client != null ? client.get(uri) : http.get(uri);
        final response = await request.timeout(requestTimeout);
        if (response.statusCode == 200) {
          final data = parseResponse(response.body, fetchedAt: _now());
          if (data == null) debugPrint('MeteoService: risposta non valida');
          return data;
        }
        debugPrint('MeteoService: HTTP ${response.statusCode}');
        // 429 = limite di richieste di Open-Meteo: riprovare subito non serve.
        riprova = response.statusCode >= 500;
      } on TimeoutException {
        debugPrint('MeteoService: timeout');
        riprova = false; // l'utente ha gia' aspettato requestTimeout
      } catch (e) {
        debugPrint('MeteoService error: $e');
        riprova = true; // errore di rete (connessione assente o caduta)
      }
      if (!riprova || tentativo == 2) return null;
      await Future.delayed(_retryDelay);
    }
    return null;
  }

  static double? _num(dynamic v) => v is num ? v.toDouble() : null;

  static dynamic _at(dynamic list, int i) =>
      list is List && i < list.length ? list[i] : null;

  /// Converte la risposta JSON di Open-Meteo. Restituisce null se mancano i
  /// dati essenziali del meteo attuale (temperatura, codice, ora). I giorni
  /// di previsione con valori mancanti vengono saltati, non fanno fallire
  /// tutta la risposta.
  @visibleForTesting
  static MeteoData? parseResponse(String body, {required DateTime fetchedAt}) {
    final dynamic json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final cur = json['current'];
    if (cur is! Map) return null;

    final temperature = _num(cur['temperature_2m']);
    final weatherCode = _num(cur['weather_code'])?.toInt();
    final time = cur['time'] is String
        ? DateTime.tryParse(cur['time'] as String)
        : null;
    if (temperature == null || weatherCode == null || time == null) {
      return null;
    }

    final current = CurrentWeatherData(
      temperature: temperature,
      apparentTemperature: _num(cur['apparent_temperature']),
      humidity: _num(cur['relative_humidity_2m']),
      windSpeed: _num(cur['wind_speed_10m']),
      precipitation: _num(cur['precipitation']),
      pressure: _num(cur['surface_pressure']),
      weatherCode: weatherCode,
      time: time,
      isDay: (_num(cur['is_day']) ?? 1) == 1,
    );

    final daily = <DailyForecast>[];
    final dai = json['daily'];
    if (dai is Map) {
      final dates = dai['time'];
      final n = dates is List ? dates.length : 0;
      for (var i = 0; i < n; i++) {
        final d = _at(dates, i);
        final date = d is String ? DateTime.tryParse(d) : null;
        final code = _num(_at(dai['weather_code'], i))?.toInt();
        final tMax = _num(_at(dai['temperature_2m_max'], i));
        final tMin = _num(_at(dai['temperature_2m_min'], i));
        if (date == null || code == null || tMax == null || tMin == null) {
          continue;
        }
        daily.add(DailyForecast(
          date: date,
          weatherCode: code,
          tempMax: tMax,
          tempMin: tMin,
          precipitationSum: _num(_at(dai['precipitation_sum'], i)) ?? 0.0,
        ));
      }
    }

    return MeteoData(current: current, daily: daily, fetchedAt: fetchedAt);
  }

  /// Descrizione testuale italiana del codice WMO
  static String descriptionFromCode(int code, {bool isDay = true}) {
    if (code == 0) return isDay ? 'Cielo sereno' : 'Notte serena';
    if (code == 1) return isDay ? 'Prevalentemente sereno' : 'Prevalentemente sereno';
    if (code == 2) return 'Parzialmente nuvoloso';
    if (code == 3) return 'Coperto';
    if (code == 45 || code == 48) return 'Nebbia';
    if (code >= 51 && code <= 55) return 'Pioggerella';
    if (code >= 56 && code <= 57) return 'Pioggerella gelata';
    if (code >= 61 && code <= 65) return 'Pioggia';
    if (code >= 66 && code <= 67) return 'Pioggia gelata';
    if (code >= 71 && code <= 75) return 'Neve';
    if (code == 77) return 'Granuli di neve';
    if (code >= 80 && code <= 82) return 'Rovesci di pioggia';
    if (code >= 85 && code <= 86) return 'Rovesci di neve';
    if (code == 95) return 'Temporale';
    if (code == 96 || code == 99) return 'Temporale con grandine';
    return 'Non disponibile';
  }
}
