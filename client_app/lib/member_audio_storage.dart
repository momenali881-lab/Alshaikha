import 'dart:convert';
import 'package:http/http.dart' as http;

class MemberAudioStorage {
  static const String _functionUrl = 'https://tyinmtjdioegzrqywjrw.supabase.co/functions/v1/rapid-responder';
  static const String _anonKey = 'sb_publishable_JroZW9wMSGPYB183XB2YJA_ebZBsZhV';

  static Future<String> playbackUrl(String pathOrUrl) async {
    if (pathOrUrl.startsWith('https://')) return pathOrUrl;
    final response = await http.post(Uri.parse(_functionUrl),
      headers: {'apikey': _anonKey, 'content-type': 'application/json'},
      body: jsonEncode({'action': 'download', 'path': pathOrUrl}))
      .timeout(const Duration(seconds: 30));
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(response.body);
      data = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      data = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300 || data['url'] is! String) {
      final detail = data['error'] ?? data['message'] ?? data['msg'];
      final suffix = detail == null ? response.body.trim() : detail.toString();
      throw StateError('تعذر تحميل البصمة الصوتية (' + response.statusCode.toString() + ')' + (suffix.isEmpty ? '' : ': ' + suffix));
    }
    return data['url'] as String;
  }
}
