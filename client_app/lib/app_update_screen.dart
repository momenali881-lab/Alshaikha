import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'client_app_update_service.dart';

class AppUpdateScreen extends StatefulWidget {
  final bool blocking;
  const AppUpdateScreen({super.key, this.blocking = false});

  @override
  State<AppUpdateScreen> createState() => _AppUpdateScreenState();
}

class _AppUpdateScreenState extends State<AppUpdateScreen> {
  bool checking = true;
  bool downloading = false;
  double progress = 0;
  String? error;
  ClientAppUpdate? update;
  String currentVersion = '';
  late Future<List<Map<String, dynamic>>> historyFuture;

  @override
  void initState() {
    super.initState();
    historyFuture = _loadHistory();
    _check();
  }

  Future<List<Map<String, dynamic>>> _loadHistory() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('app_update_releases')
        .orderBy('createdAt', descending: true)
        .limit(10)
        .get();
    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  Widget _historySection() => ExpansionTile(
    leading: const Icon(Icons.history_rounded),
    title: const Text('سجل التغييرات'),
    children: [
      FutureBuilder<List<Map<String, dynamic>>>(
        future: historyFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const ListTile(title: Text('تعذر تحميل سجل التغييرات حالياً'));
          }
          final releases = snapshot.data ?? [];
          if (releases.isEmpty) return const ListTile(title: Text('لا توجد إصدارات منشورة بعد'));
          return Column(children: releases.map((release) => ListTile(
            dense: true,
            title: Text('${release['versionName'] ?? 'إصدار'} • بناء ${release['versionCode'] ?? '-'}'),
            subtitle: Text((release['releaseNotes'] ?? 'لا توجد ملاحظات').toString()),
            trailing: release['forceUpdate'] == true
                ? const Icon(Icons.priority_high_rounded, color: Colors.red)
                : null,
          )).toList());
        },
      ),
    ],
  );

  Future<void> _check() async {
    setState(() { checking = true; error = null; });
    try {
      final info = await PackageInfo.fromPlatform();
      final found = await ClientAppUpdateService.check();
      if (!mounted) return;
      setState(() {
        currentVersion = '${info.version} (${info.buildNumber})';
        update = found;
        checking = false;
      });
    } catch (e) {
      if (mounted) setState(() { checking = false; error = 'تعذر التحقق من التحديثات. تحقق من اتصال الإنترنت ثم أعد المحاولة.'; });
    }
  }

  Future<void> _install() async {
    final selected = update;
    if (selected == null) return;
    setState(() { downloading = true; progress = 0; error = null; });
    try {
      await ClientAppUpdateService.downloadAndInstall(
        selected,
        onProgress: (received, total) {
          if (mounted && total > 0) setState(() => progress = received / total);
        },
      );
    } catch (e) {
      if (mounted) setState(() => error = 'تعذر تنزيل التحديث أو فتح المثبّت: $e');
    } finally {
      if (mounted) setState(() => downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.blocking && update?.forceUpdate != true,
    child: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.blocking && update?.forceUpdate != true,
          title: const Text('تحديث التطبيق'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 18),
            const Icon(Icons.system_update_alt_rounded, size: 64, color: Color(0xFFC49A55)),
            const SizedBox(height: 16),
            const Text('تحديث تطبيق الشيخة', textAlign: TextAlign.center,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text('الإصدار المثبت: ${currentVersion.isEmpty ? 'جارٍ القراءة...' : currentVersion}',
              textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
            const SizedBox(height: 24),
            if (checking) const Center(child: CircularProgressIndicator())
            else if (update == null) ...[
              if (error == null) ...[
                const Icon(Icons.check_circle_outline_rounded, size: 38, color: Colors.green),
                const SizedBox(height: 8),
                const Text('تطبيقك محدّث إلى آخر إصدار متاح.', textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w700)),
              ] else
                Text(error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton.icon(onPressed: _check, icon: const Icon(Icons.refresh), label: const Text('التحقق مرة أخرى')),
            ] else ...[
              Text('يتوفر الإصدار ${update!.versionName} (رقم البناء ${update!.versionCode})',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              if (update!.forceUpdate) ...[
                const SizedBox(height: 10),
                const Text('هذا تحديث إلزامي. يجب تثبيته للمتابعة.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.red, fontWeight: FontWeight.w800)),
              ],
              if (update!.releaseNotes.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text('ما الجديد؟', style: TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(update!.releaseNotes),
              ],
              const SizedBox(height: 22),
              if (downloading) ...[
                LinearProgressIndicator(value: progress > 0 ? progress : null),
                const SizedBox(height: 8),
                Text(progress > 0 ? 'جارٍ التنزيل ${(progress * 100).toStringAsFixed(0)}٪' : 'جارٍ تجهيز التنزيل...',
                  textAlign: TextAlign.center),
              ] else FilledButton.icon(
                onPressed: _install,
                icon: const Icon(Icons.download_rounded),
                label: const Text('تنزيل التحديث وتثبيته'),
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
              ],
              if (!update!.forceUpdate && !widget.blocking)
                TextButton(onPressed: _check, child: const Text('التحقق مجدداً')),
            ],
            const SizedBox(height: 18),
            _historySection(),
          ],
        ),
      ),
    ),
  );
}
