import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mi_chat_app/config/supabase_config.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WhatsApp-style local media storage with ephemeral cloud relay.
///
/// Flow:
/// 1. Sender saves a copy of the image/voice note locally on device.
/// 2. Sender temporarily uploads to Supabase Storage so the receiver can fetch it.
/// 3. Receiver downloads the file into local device storage (`mi_chat_media/`).
/// 4. Once downloaded by the receiver, the temporary cloud copy is deleted from
///    Supabase Storage — keeping the cloud database/storage nearly empty!
class LocalMediaService {
  LocalMediaService._();
  static final LocalMediaService instance = LocalMediaService._();

  static const String _prefPrefix = 'local_media_path_';

  Future<Directory> _mediaDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/mi_chat_media');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Returns cached local File for a given message ID or remote URL if it exists.
  Future<File?> getCachedFile(String key) async {
    if (key.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('$_prefPrefix$key');
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (await file.exists()) return file;
    return null;
  }

  /// Saves a copy of a sent file locally so sender never needs to re-download it.
  Future<File> saveSentFileLocally({
    required String key,
    required File sourceFile,
    required String extension,
  }) async {
    final dir = await _mediaDir();
    final safeName = key.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final dest = File('${dir.path}/$safeName.$extension');
    final copied = await sourceFile.copy(dest.path);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefPrefix$key', copied.path);
    return copied;
  }

  /// Downloads remote media to local device storage once, caches it permanently
  /// on device, and optionally deletes the temporary relay copy from Supabase Storage.
  Future<File?> downloadAndCache({
    required String key,
    required String remoteUrl,
    required String extension,
    bool deleteCloudAfterDownload = false,
  }) async {
    final existing = await getCachedFile(key);
    if (existing != null) return existing;

    if (remoteUrl.trim().isEmpty) return null;

    try {
      final response = await http
          .get(Uri.parse(remoteUrl))
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }

      final dir = await _mediaDir();
      final safeName = key.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final dest = File('${dir.path}/$safeName.$extension');
      await dest.writeAsBytes(response.bodyBytes, flush: true);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefPrefix$key', dest.path);

      // Delete temporary relay file from Supabase Storage after receiver downloads it!
      if (deleteCloudAfterDownload) {
        await _tryDeleteCloudObject(remoteUrl);
      }

      return dest;
    } catch (_) {
      return null;
    }
  }

  Future<void> _tryDeleteCloudObject(String remoteUrl) async {
    try {
      final marker = '/storage/v1/object/public/${SupabaseConfig.mediaBucket}/';
      final idx = remoteUrl.indexOf(marker);
      if (idx == -1) return;
      final objectPath = remoteUrl.substring(idx + marker.length).split('?').first;
      if (objectPath.isEmpty) return;

      await SupabaseService.instance.client.storage
          .from(SupabaseConfig.mediaBucket)
          .remove([objectPath]);
    } catch (_) {
      // Ignore deletion errors (e.g. if already removed or sender deleted)
    }
  }
}
