import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mi_chat_app/config/update_config.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppReleaseInfo {
  final String version;
  final String tagName;
  final String releaseNotes;
  final String apkDownloadUrl;
  final String apkFileName;
  final int apkSizeBytes;

  const AppReleaseInfo({
    required this.version,
    required this.tagName,
    required this.releaseNotes,
    required this.apkDownloadUrl,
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

  Future<String> getCurrentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Checks GitHub Releases API for a newer APK release.
  /// Returns [AppReleaseInfo] if an update is available, otherwise `null`.
  Future<AppReleaseInfo?> checkForUpdate() async {
    if (kIsWeb || !Platform.isAndroid) return null;

    final currentVersion = await getCurrentVersion();

    final response = await http.get(
      Uri.parse(UpdateConfig.latestReleaseApiUrl),
      headers: const {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      },
    ).timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      return null;
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final tagName = (data['tag_name'] ?? '').toString();
    final remoteVersion = _normalizeVersion(tagName);

    if (remoteVersion.isEmpty || !isNewerVersion(remoteVersion, currentVersion)) {
      return null;
    }

    final assets = (data['assets'] as List?) ?? [];
    Map<String, dynamic>? apkAsset;
    for (final raw in assets) {
      final asset = raw as Map<String, dynamic>;
      final name = (asset['name'] ?? '').toString().toLowerCase();
      if (name.endsWith('.apk')) {
        apkAsset = asset;
        break;
      }
    }

    if (apkAsset == null) return null;

    final downloadUrl = (apkAsset['browser_download_url'] ?? '').toString();
    if (downloadUrl.isEmpty) return null;

    return AppReleaseInfo(
      version: remoteVersion,
      tagName: tagName,
      releaseNotes: (data['body'] ?? 'Bug fixes and improvements.').toString(),
      apkDownloadUrl: downloadUrl,
      apkFileName: (apkAsset['name'] ?? 'MI-Chat-$remoteVersion.apk').toString(),
      apkSizeBytes: (apkAsset['size'] as int?) ?? 0,
    );
  }

  /// Downloads the APK to temporary cache storage and launches Android installer.
  Future<void> downloadAndInstallApk({
    required AppReleaseInfo release,
    required void Function(double progress, int receivedBytes, int totalBytes)
        onProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final filePath = '${tempDir.path}/${release.apkFileName}';
    final file = File(filePath);

    if (await file.exists()) {
      await file.delete();
    }

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(release.apkDownloadUrl));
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

  /// Compares semantic versions like "1.0.2" > "1.0.1".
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
