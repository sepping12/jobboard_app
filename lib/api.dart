import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

/// Client verso il back-end. Mantiene URL del server e sessione azienda
/// (persistiti con shared_preferences).
class Api extends ChangeNotifier {
  static final Api instance = Api._();
  Api._();

  late SharedPreferences _prefs;
  String baseUrl = 'http://10.0.2.2:8080'; // 10.0.2.2 = PC host visto dall'emulatore
  String? token;
  String? companyName;

  bool get loggedIn => token != null;

  /// Incrementato quando i dati cambiano: gli elenchi si ricaricano.
  int revision = 0;
  void bump() {
    revision++;
    notifyListeners();
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    baseUrl = _prefs.getString('baseUrl') ?? baseUrl;
    token = _prefs.getString('token');
    companyName = _prefs.getString('companyName');
  }

  Future<void> setBaseUrl(String url) async {
    baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    await _prefs.setString('baseUrl', baseUrl);
    notifyListeners();
  }

  Map<String, String> get _auth => token == null ? {} : {'Authorization': 'Bearer $token'};
  Map<String, String> get _jsonHeaders => {'Content-Type': 'application/json', ..._auth};

  dynamic _decode(http.Response r) {
    final body = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 200 && r.statusCode < 300) return body;
    if (r.statusCode == 401 && token != null) {
      _clearSession();
    }
    throw ApiException(body is Map && body['error'] != null ? body['error'] : 'Errore ${r.statusCode}');
  }

  Future<T> _wrap<T>(Future<T> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 15));
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('Server non raggiungibile ($baseUrl). Controlla l\'indirizzo nelle impostazioni.');
    }
  }

  Future<void> _clearSession() async {
    token = null;
    companyName = null;
    await _prefs.remove('token');
    await _prefs.remove('companyName');
    notifyListeners();
  }

  // R1
  Future<void> register(String name, String email, String password) => _wrap(() async {
        final r = await http.post(Uri.parse('$baseUrl/register'),
            headers: _jsonHeaders, body: jsonEncode({'name': name, 'email': email, 'password': password}));
        _decode(r);
      });

  // R2
  Future<void> login(String email, String password) => _wrap(() async {
        final r = await http.post(Uri.parse('$baseUrl/login'),
            headers: _jsonHeaders, body: jsonEncode({'email': email, 'password': password}));
        final b = _decode(r);
        token = b['token'];
        companyName = b['company']['name'];
        await _prefs.setString('token', token!);
        await _prefs.setString('companyName', companyName!);
        notifyListeners();
      });

  // R3
  Future<void> logout() async {
    try {
      await http.post(Uri.parse('$baseUrl/logout'), headers: _auth).timeout(const Duration(seconds: 5));
    } catch (_) {}
    await _clearSession();
  }

  // R5
  Future<List<Map<String, dynamic>>> jobs() => _wrap(() async {
        final r = await http.get(Uri.parse('$baseUrl/jobs'));
        return (_decode(r) as List).cast<Map<String, dynamic>>();
      });

  // R4
  Future<void> createJob(String title, String description, String location) => _wrap(() async {
        final r = await http.post(Uri.parse('$baseUrl/jobs'),
            headers: _jsonHeaders,
            body: jsonEncode({'title': title, 'description': description, 'location': location}));
        _decode(r);
        bump();
      });

  // R7
  Future<List<Map<String, dynamic>>> myJobs() => _wrap(() async {
        final r = await http.get(Uri.parse('$baseUrl/my/jobs'), headers: _auth);
        return (_decode(r) as List).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> applications(String jobId) => _wrap(() async {
        final r = await http.get(Uri.parse('$baseUrl/my/jobs/$jobId/applications'), headers: _auth);
        return (_decode(r) as List).cast<Map<String, dynamic>>();
      });

  /// Scarica il curriculum (solo l'azienda proprietaria dell'annuncio può farlo).
  Future<Uint8List> downloadCv(String applicationId) => _wrap(() async {
        final r = await http.get(Uri.parse('$baseUrl/applications/$applicationId/cv'), headers: _auth);
        if (r.statusCode != 200) _decode(r);
        return r.bodyBytes;
      });

  // R6
  Future<void> apply(String jobId, Map<String, String> fields, String cvPath, String cvName) => _wrap(() async {
        final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/jobs/$jobId/applications'))
          ..fields.addAll(fields)
          ..files.add(await http.MultipartFile.fromPath('cv', cvPath, filename: cvName));
        final r = await http.Response.fromStream(await req.send());
        _decode(r);
        bump();
      });
}
