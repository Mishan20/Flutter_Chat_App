import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppReleaseInfo {
  final String version;
  final String tagName;
  final String releaseNotes;
  final String storagePath;
  final String apkFileName;
  final int apkSizeBytes;

  const AppReleaseInfo({
    required this.version,
    required this.tagName,
    required this.releaseNotes,
    required this.storagePath,
    required this.apkFileName,
    required this.apkSizeBytes,
  });

  String get formattedSize {
    if (apkSizeBytes <= 0) return '';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

class UpdateService {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const String _bucket = 'app-releases';

  Future<String> getCurrentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  Future<String> getCurrentVersionFull() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}+${info.buildNumber}';
  }

  /// Checks private Supabase `app_versions` table for a newer APK.
  /// Only works for authenticated (logged-in) users.
  Future<AppReleaseInfo?> checkForUpdate() async {
    if (kIsWeb || !Platform.isAndroid) return null;

    final service = SupabaseService.instance;
    if (!service.isReady || service.currentUserId == null) return null;

    final currentVersion = await getCurrentVersion();

    final rows = await service.client
        .from('app_versions')
        .select()
        .order('created_at', ascending: false)
        .limit(1);

    if (rows.isEmpty) return null;
    final data = rows.first;

    final remoteVersion = _normalizeVersion((data['version'] ?? '').toString());
    if (remoteVersion.isEmpty || !isNewerVersion(remoteVersion, currentVersion)) {
      return null;
    }

    final storagePath = (data['storage_path'] ?? '').toString();
    if (storagePath.isEmpty) return null;

    return AppReleaseInfo(
      version: remoteVersion,
      tagName: 'v$remoteVersion',
      releaseNotes:
          (data['release_notes'] ?? 'Bug fixes and improvements.').toString(),
      storagePath: storagePath,
      apkFileName: (data['file_name'] ?? 'MI-Chat-v$remoteVersion.apk').toString(),
      apkSizeBytes: (data['file_size_bytes'] is int)
          ? data['file_size_bytes'] as int
          : int.tryParse(data['file_size_bytes']?.toString() ?? '') ?? 0,
    );
  }

  /// Generates a short-lived private signed URL (5 min), downloads the APK,
  /// and launches the Android package installer.
  Future<void> downloadAndInstallApk({
    required AppReleaseInfo release,
    required void Function(double progress, int receivedBytes, int totalBytes)
        onProgress,
  }) async {
    final service = SupabaseService.instance;

    // 5-minute private signed URL (only works for authenticated user)
    final signedUrl = await service.client.storage
        .from(_bucket)
        .createSignedUrl(release.storagePath, 300);

    final tempDir = await getTemporaryDirectory();
    final filePath = '${tempDir.path}/${release.apkFileName}';
    final file = File(filePath);

    if (await file.exists()) {
      await file.delete();
    }

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(signedUrl));
      final streamed = await client.send(request);

      if (streamed.statusCode != 200) {
        throw Exception('Download failed (HTTP ${streamed.statusCode})');
      }

      final totalBytes = streamed.contentLength ?? release.apkSizeBytes;
      int receivedBytes = 0;

      final sink = file.openWrite();
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final progress =
            totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
        onProgress(progress, receivedBytes, totalBytes);
      }
      await sink.flush();
      await sink.close();
    } finally {
      client.close();
    }

    final result = await OpenFilex.open(
      filePath,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      throw Exception(
        result.message.isNotEmpty
            ? result.message
            : 'Could not launch APK installer.',
      );
    }
  }

  String _normalizeVersion(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    return cleaned.split('+').first.split('-').first;
  }

  bool isNewerVersion(String remote, String current) {
    final rParts = _normalizeVersion(remote)
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final cParts = _normalizeVersion(current)
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();

    final maxLen = rParts.length > cParts.length ? rParts.length : cParts.length;
    for (int i = 0; i < maxLen; i++) {
      final r = i < rParts.length ? rParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }
    return false;
  }
}
