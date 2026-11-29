import 'dart:convert';
import 'package:http/http.dart' as http;

class MemberAudioStorage {
  static const String _functionUrl = 'https://tyinmtjdioegzrqywjrw.supabase.co/functions/v1/member-audio';
  static const String _anonKey = 'sb_publishable_JroZW9wMSGPYB183XB2YJA_ebZBsZhV';

  static Future<String> playbackUrl(String pathOrUrl) async {
    if (pathOrUrl.startsWith('https://')) return pathOrUrl;
    final response = await http.post(Uri.parse(_functionUrl),
      headers: {'apikey': _anonKey, 'content-type': 'application/json'},
      body: jsonEncode({'action': 'download', 'path': pathOrUrl}))
      .timeout(const Duration(seconds: 30));
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300 || data['url'] is! String) {
      throw StateError((data['error'] ?? 'تعذر تحميل البصمة الصوتية').toString());
    }
    return data['url'] as String;
  }
}
