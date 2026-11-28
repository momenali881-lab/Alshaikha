import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class ClientAppUpdate {
  final int versionCode;
  final String versionName;
  final String downloadUrl;
  final bool forceUpdate;
  final String releaseNotes;
  final int fileSize;

  const ClientAppUpdate({
    required this.versionCode,
    required this.versionName,
    required this.downloadUrl,
    required this.forceUpdate,
    required this.releaseNotes,
    required this.fileSize,
  });

  factory ClientAppUpdate.fromMap(Map<String, dynamic> data) => ClientAppUpdate(
    versionCode: int.tryParse('${data['versionCode'] ?? ''}') ?? 0,
    versionName: (data['versionName'] ?? '').toString(),
    downloadUrl: (data['downloadUrl'] ?? '').toString(),
    forceUpdate: data['forceUpdate'] == true,
    releaseNotes: (data['releaseNotes'] ?? '').toString(),
    fileSize: int.tryParse('${data['fileSize'] ?? ''}') ?? 0,
  );
}

class ClientAppUpdateService {
  static Future<int> currentBuildNumber() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  static Future<ClientAppUpdate?> check() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('app_updates').doc('client').get();
    if (!snapshot.exists) return null;
    final update = ClientAppUpdate.fromMap(snapshot.data() ?? {});
    if (update.versionCode <= await currentBuildNumber() ||
        update.downloadUrl.isEmpty) return null;
    return update;
  }

  static Future<void> downloadAndInstall(
    ClientAppUpdate update, {
    required void Function(int received, int total) onProgress,
  }) async {
    final directory = await getApplicationSupportDirectory();
    final apk = File('${directory.path}/alshaikha-client-update-${update.versionCode}.apk');
    await Dio().download(
      update.downloadUrl,
      apk.path,
      deleteOnError: true,
      onReceiveProgress: onProgress,
      options: Options(
        followRedirects: true,
        receiveTimeout: const Duration(minutes: 10),
        sendTimeout: const Duration(minutes: 2),
      ),
    );
    if (!await apk.exists() || await apk.length() < 1024) {
      throw StateError('ملف التحديث الذي تم تنزيله غير مكتمل');
    }
    final result = await OpenFilex.open(
      apk.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      throw StateError(result.message.isEmpty
          ? 'تعذر فتح مثبت تطبيق Android'
          : result.message);
    }
  }
}
