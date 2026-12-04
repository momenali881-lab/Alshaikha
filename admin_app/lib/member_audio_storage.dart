import 'dart:typed_data';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

class MemberAudioStorage {
  static const int maxBytes = 10 * 1024 * 1024;
  static const Set<String> extensions = {'mp3', 'm4a', 'wav', 'aac', 'ogg', 'opus'};
  static const String _functionUrl = 'https://tyinmtjdioegzrqywjrw.supabase.co/functions/v1/rapid-responder';
  static const String _anonKey = 'sb_publishable_JroZW9wMSGPYB183XB2YJA_ebZBsZhV';

  static String contentType(String extension) => switch (extension.toLowerCase()) {
    'mp3' => 'audio/mpeg', 'm4a' => 'audio/mp4', 'wav' => 'audio/wav',
    'aac' => 'audio/aac', 'ogg' => 'audio/ogg', 'opus' => 'audio/opus',
    _ => 'application/octet-stream',
  };

  static Future<Map<String, String>> _adminRequest(Map<String, dynamic> body) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('يجب تسجيل الدخول بحساب الإدارة');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('تعذر التحقق من حساب الإدارة');
    final response = await http.post(Uri.parse(_functionUrl),
      headers: {'apikey': _anonKey, 'authorization': 'Bearer $token', 'content-type': 'application/json'},
      body: jsonEncode(body)).timeout(const Duration(seconds: 30));
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(response.body);
      data = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      data = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = data['error'] ?? data['message'] ?? data['msg'];
      final suffix = detail == null ? response.body.trim() : detail.toString();
      throw StateError('تعذر تنفيذ العملية (' + response.statusCode.toString() + ')' + (suffix.isEmpty ? '' : ': ' + suffix));
    }
    return data.map((key, value) => MapEntry(key, value?.toString() ?? ''));
  }

  static Future<Map<String, String>> upload(PlatformFile file, String memberId) async {
    final extension = (file.extension ?? '').toLowerCase();
    if (!extensions.contains(extension)) throw Exception('صيغة الملف غير مدعومة');
    if (file.size <= 0 || file.size > maxBytes) throw Exception('يجب ألا يتجاوز حجم الملف 10 ميغابايت');
    final Uint8List? bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) throw Exception('تعذر قراءة الملف الصوتي من الهاتف');

    final path = 'members/$memberId/voice.$extension';
    final signed = await _adminRequest({'action': 'upload', 'path': path});
    final uploadUrl = signed['url'] ?? '';
    if (uploadUrl.isEmpty) throw StateError('لم يتم إنشاء رابط رفع صالح');
    final response = await http.put(Uri.parse(uploadUrl),
      headers: {'content-type': contentType(extension), 'x-upsert': 'true'}, body: bytes)
      .timeout(const Duration(minutes: 3));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('فشل رفع الملف الصوتي (' + response.statusCode.toString() + ')');
    }
    final playback = await _adminRequest({'action': 'download', 'path': path});
    return {'url': playback['url'] ?? '', 'path': path, 'name': file.name};
  }

  static Future<String> playbackUrl(String pathOrUrl) async {
    if (pathOrUrl.startsWith('https://')) return pathOrUrl;
    final data = await _adminRequest({'action': 'download', 'path': pathOrUrl});
    final url = data['url'] ?? '';
    if (url.isEmpty) throw StateError('تعذر إنشاء رابط تشغيل البصمة الصوتية');
    return url;
  }

  static Future<void> delete(String? path) async {
    if (path == null || path.isEmpty) return;
    if (path.startsWith('member_audio/')) {
      await FirebaseStorage.instance.ref().child(path).delete();
      return;
    }
    await _adminRequest({'action': 'delete', 'path': path});
  }
}
