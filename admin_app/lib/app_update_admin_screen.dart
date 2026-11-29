import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AdminAppUpdateScreen extends StatefulWidget {
  const AdminAppUpdateScreen({super.key});
  @override
  State<AdminAppUpdateScreen> createState() => _AdminAppUpdateScreenState();
}

class _AdminAppUpdateScreenState extends State<AdminAppUpdateScreen> {
  final versionName = TextEditingController();
  final versionCode = TextEditingController();
  final releaseNotes = TextEditingController();
  PlatformFile? apk;
  bool forceUpdate = false;
  bool busy = false;
  double progress = 0;
  Map<String, dynamic>? published;

  @override
  void initState() { super.initState(); _loadPublished(); }
  @override
  void dispose() { versionName.dispose(); versionCode.dispose(); releaseNotes.dispose(); super.dispose(); }

  Future<void> _loadPublished() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('app_updates').doc('client').get();
      if (!mounted) return;
      if (doc.exists) {
        final data = doc.data()!;
        setState(() {
          published = data;
          versionName.text = (data['versionName'] ?? '').toString();
          versionCode.text = (data['versionCode'] ?? '').toString();
          releaseNotes.text = (data['releaseNotes'] ?? '').toString();
          forceUpdate = data['forceUpdate'] == true;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickApk() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: const ['apk'], withData: false,
    );
    if (result == null || result.files.isEmpty) return;
    final selected = result.files.single;
    if (selected.path == null) {
      _message('تعذر الوصول إلى الملف المحدد. اختر ملف APK من ذاكرة الجهاز.');
      return;
    }
    if (selected.size > 200 * 1024 * 1024) {
      _message('حجم ملف APK يجب ألا يتجاوز 200 ميغابايت.');
      return;
    }
    try {
      final info = await const MethodChannel('al_sheikha/apk_info')
          .invokeMapMethod<String, dynamic>('getApkInfo', {'path': selected.path});
      if (info == null || info['packageName'] != 'com.example.al_sheikha_client') {
        _message('ملف APK المحدد ليس نسخة تطبيق العميل.');
        return;
      }
      setState(() {
        apk = selected;
        versionName.text = (info['versionName'] ?? '').toString();
        versionCode.text = (info['versionCode'] ?? '').toString();
      });
    } catch (e) {
      _message('تعذر قراءة معلومات الإصدار من APK: $e');
    }
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _publish() async {
    final name = versionName.text.trim();
    final code = int.tryParse(versionCode.text.trim());
    if (apk?.path == null) { _message('اختر ملف APK أولاً.'); return; }
    if (name.isEmpty || code == null || code < 2) {
      _message('أدخل اسم الإصدار ورقم بناء صحيحاً أكبر من 1.'); return;
    }
    final oldCode = int.tryParse('${published?['versionCode'] ?? '0'}') ?? 0;
    if (code <= oldCode) { _message('رقم البناء يجب أن يكون أكبر من الإصدار المنشور حالياً.'); return; }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) { _message('يجب تسجيل الدخول بحساب الإدارة.'); return; }

    setState(() { busy = true; progress = 0; });
    try {
      final file = File(apk!.path!);
      final storagePath = 'app_updates/client/alshaikha-client-$code.apk';
      final reference = FirebaseStorage.instance.ref().child(storagePath);
      final task = reference.putFile(
        file,
        SettableMetadata(contentType: 'application/vnd.android.package-archive'),
      );
      task.snapshotEvents.listen((snapshot) {
        if (mounted && snapshot.totalBytes > 0) {
          setState(() => progress = snapshot.bytesTransferred / snapshot.totalBytes);
        }
      });
      await task;
      final url = await reference.getDownloadURL();
      final uploadedSize = await file.length();
      final firestore = FirebaseFirestore.instance;
      final batch = firestore.batch();
      final releaseData = {
        'platform': 'android',
        'versionName': name,
        'versionCode': code,
        'downloadUrl': url,
        'storagePath': storagePath,
        'fileSize': uploadedSize,
        'forceUpdate': forceUpdate,
        'releaseNotes': releaseNotes.text.trim(),
        'uploadedBy': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
      };
      batch.set(firestore.collection('app_updates').doc('client'), releaseData);
      batch.set(firestore.collection('app_update_releases').doc('client_$code'), {
        ...releaseData,
        'downloadUrl': null,
      });
      await batch.commit();;
      if (!mounted) return;
      setState(() {
        published = {
          'versionName': name, 'versionCode': code, 'forceUpdate': forceUpdate,
          'releaseNotes': releaseNotes.text.trim(), 'fileSize': uploadedSize,
        };
        apk = null;
      });
      _message('تم نشر تحديث العميل بنجاح.');
    } catch (e) {
      _message('فشل نشر التحديث: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('إدارة تحديث تطبيق العميل')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('الإصدار المنشور حالياً', style: TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(published == null ? 'لا يوجد تحديث منشور بعد' :
                '${published!['versionName'] ?? '-'}  •  بناء ${published!['versionCode'] ?? '-'}'),
              const Divider(height: 26),
              const Text('رفع تحديث جديد', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: busy ? null : _pickApk,
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(apk == null ? 'اختيار ملف APK من الهاتف' : apk!.name),
              ),
              const SizedBox(height: 10),
              TextField(controller: versionName, decoration: const InputDecoration(
                labelText: 'اسم الإصدار', hintText: 'مثال: 1.0.1')),
              const SizedBox(height: 10),
              TextField(controller: versionCode, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'رقم البناء (Build number)')),
              const SizedBox(height: 10),
              TextField(controller: releaseNotes, maxLines: 4,
                decoration: const InputDecoration(labelText: 'ملاحظات التحديث', hintText: 'اكتب ما الجديد في هذا الإصدار')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تحديث إلزامي'),
                subtitle: const Text('يمنع متابعة استخدام التطبيق قبل تثبيت التحديث'),
                value: forceUpdate,
                onChanged: busy ? null : (value) => setState(() => forceUpdate = value),
              ),
              if (busy) ...[
                LinearProgressIndicator(value: progress > 0 ? progress : null),
                const SizedBox(height: 8),
                Text('جارٍ رفع الملف ${(progress * 100).toStringAsFixed(0)}٪', textAlign: TextAlign.center),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy ? null : _publish,
                icon: const Icon(Icons.cloud_upload_rounded),
                label: const Text('نشر التحديث للعملاء'),
              ),
              const SizedBox(height: 8),
              const Text(
                'تنبيه: يجب أن يكون ملف APK مبنياً بمعرّف الحزمة نفسه وموقّعاً بمفتاح التوقيع نفسه المستخدم في النسخة المثبتة. أدخل رقم البناء الموجود داخل APK، واجعله أعلى من الإصدار الحالي.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ))),
        ],
      ),
    ),
  );
}
