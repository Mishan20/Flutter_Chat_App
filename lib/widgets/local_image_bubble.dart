import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mi_chat_app/services/local_media_service.dart';

/// Displays a chat image from LOCAL device storage.
/// If not yet cached locally, downloads it once from the temporary Supabase
/// relay, saves it locally, and deletes the cloud copy after download!
class LocalImageBubble extends StatefulWidget {
  final String messageId;
  final String remoteUrl;
  final bool isMine;
  final String? caption;

  const LocalImageBubble({
    super.key,
    required this.messageId,
    required this.remoteUrl,
    required this.isMine,
    this.caption,
  });

  @override
  State<LocalImageBubble> createState() => _LocalImageBubbleState();
}

class _LocalImageBubbleState extends State<LocalImageBubble> {
  File? _localFile;
  bool _loading = true;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final media = LocalMediaService.instance;
    final key = widget.messageId;

    // 1. Always check local device cache first (works offline forever!)
    final cached = await media.getCachedFile(key);
    if (cached != null) {
      if (mounted) {
        setState(() {
          _localFile = cached;
          _loading = false;
        });
      }
      return;
    }

    // 2. Download once from temporary Supabase relay & delete cloud copy for receiver!
    final downloaded = await media.downloadAndCache(
      key: key,
      remoteUrl: widget.remoteUrl,
      extension: 'jpg',
      deleteCloudAfterDownload: !widget.isMine,
    );

    if (mounted) {
      setState(() {
        _localFile = downloaded;
        _loading = false;
        _unavailable = downloaded == null;
      });
    }
  }

  void _openFullScreen(File file) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          body: Column(
            children: [
              Expanded(
                child: Center(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Image.file(file, fit: BoxFit.contain),
                  ),
                ),
              ),
              if (widget.caption != null && widget.caption!.trim().isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  color: Colors.black87,
                  child: Text(
                    widget.caption!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Container(
        width: 235,
        height: 180,
        decoration: BoxDecoration(
          color: Colors.black12,
          borderRadius: BorderRadius.circular(11),
        ),
        alignment: Alignment.center,
        child: const CircularProgressIndicator(strokeWidth: 2),
      );
    }

    if (_unavailable || _localFile == null) {
      return Container(
        width: 235,
        height: 130,
        decoration: BoxDecoration(
          color: Colors.black12,
          borderRadius: BorderRadius.circular(11),
        ),
        alignment: Alignment.center,
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.image_not_supported_outlined, size: 32, color: Colors.grey),
            SizedBox(height: 6),
            Text(
              'Media stored on receiver device',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: () => _openFullScreen(_localFile!),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.file(
          _localFile!,
          width: 235,
          height: 235,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}
