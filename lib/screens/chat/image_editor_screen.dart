import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

class EditedImageResult {
  final File file;
  final String caption;
  const EditedImageResult({required this.file, required this.caption});
}

class _DrawStroke {
  final List<Offset> points;
  final Color color;
  _DrawStroke(this.points, this.color);
}

class ImageEditorScreen extends StatefulWidget {
  final File imageFile;
  final String sendButtonTooltip;

  const ImageEditorScreen({
    super.key,
    required this.imageFile,
    this.sendButtonTooltip = 'Send',
  });

  @override
  State<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends State<ImageEditorScreen> {
  final _captureKey = GlobalKey();
  final _captionCtrl = TextEditingController();

  final List<_DrawStroke> _strokes = [];
  _DrawStroke? _activeStroke;

  bool _isDrawingMode = false;
  Color _brushColor = const Color(0xFF00E676);
  int _quarterTurns = 0;
  String? _overlayText;
  Offset _textOffset = const Offset(0.5, 0.5);
  bool _saving = false;

  static const List<Color> _palette = [
    Color(0xFF00E676),
    Color(0xFFFFFFFF),
    Color(0xFFFF5252),
    Color(0xFFFFEB3B),
    Color(0xFF40C4FF),
    Color(0xFFE040FB),
  ];

  @override
  void dispose() {
    _captionCtrl.dispose();
    super.dispose();
  }

  Future<void> _addTextOverlay() async {
    final ctrl = TextEditingController(text: _overlayText ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1F2C34),
        title: const Text('Add Text', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Type text overlay...',
            hintStyle: TextStyle(color: Colors.white54),
          ),
        ),
        actions: [
          if (_overlayText != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Remove', style: TextStyle(color: Colors.redAccent)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text != null && mounted) {
      setState(() => _overlayText = text.isEmpty ? null : text);
    }
  }

  Future<void> _exportAndSend() async {
    if (_saving) return;
    setState(() => _saving = true);

    try {
      File outputFile = widget.imageFile;
      final hasEdits =
          _strokes.isNotEmpty || _quarterTurns % 4 != 0 || _overlayText != null;

      if (hasEdits) {
        final boundary = _captureKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary != null) {
          final image = await boundary.toImage(pixelRatio: 2.0);
          final byteData =
              await image.toByteData(format: ui.ImageByteFormat.png);
          if (byteData != null) {
            final tempDir = await getTemporaryDirectory();
            final editedPath =
                '${tempDir.path}/edited_${DateTime.now().millisecondsSinceEpoch}.png';
            outputFile = await File(editedPath)
                .writeAsBytes(byteData.buffer.asUint8List());
          }
        }
      }

      if (!mounted) return;
      Navigator.of(context).pop(
        EditedImageResult(
          file: outputFile,
          caption: _captionCtrl.text.trim(),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not process image.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.watch<ThemeProvider>().accentColor;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // Editable Image Canvas
            Center(
              child: RepaintBoundary(
                key: _captureKey,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return GestureDetector(
                      onPanStart: _isDrawingMode
                          ? (details) {
                              setState(() {
                                _activeStroke = _DrawStroke(
                                  [details.localPosition],
                                  _brushColor,
                                );
                                _strokes.add(_activeStroke!);
                              });
                            }
                          : null,
                      onPanUpdate: _isDrawingMode
                          ? (details) {
                              setState(() {
                                _activeStroke?.points.add(details.localPosition);
                              });
                            }
                          : null,
                      onPanEnd: _isDrawingMode
                          ? (_) => _activeStroke = null
                          : null,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          RotatedBox(
                            quarterTurns: _quarterTurns,
                            child: Image.file(
                              widget.imageFile,
                              fit: BoxFit.contain,
                            ),
                          ),
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _DoodlePainter(_strokes),
                            ),
                          ),
                          if (_overlayText != null && _overlayText!.isNotEmpty)
                            Positioned(
                              left: constraints.maxWidth * _textOffset.dx - 80,
                              top: constraints.maxHeight * _textOffset.dy - 24,
                              child: GestureDetector(
                                onPanUpdate: (d) {
                                  if (_isDrawingMode) return;
                                  setState(() {
                                    _textOffset = Offset(
                                      (_textOffset.dx +
                                              d.delta.dx / constraints.maxWidth)
                                          .clamp(0.15, 0.85),
                                      (_textOffset.dy +
                                              d.delta.dy / constraints.maxHeight)
                                          .clamp(0.1, 0.9),
                                    );
                                  });
                                },
                                child: Container(
                                  constraints:
                                      const BoxConstraints(maxWidth: 240),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _overlayText!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: _brushColor,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),

            // Top Toolbar (Close, Undo, Rotate, Text, Draw)
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Row(
                children: [
                  _ToolCircleButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (_strokes.isNotEmpty) ...[
                    _ToolCircleButton(
                      icon: Icons.undo_rounded,
                      onTap: () => setState(() => _strokes.removeLast()),
                    ),
                    const SizedBox(width: 8),
                  ],
                  _ToolCircleButton(
                    icon: Icons.rotate_right_rounded,
                    onTap: () => setState(() => _quarterTurns++),
                  ),
                  const SizedBox(width: 8),
                  _ToolCircleButton(
                    icon: Icons.title_rounded,
                    active: _overlayText != null,
                    activeColor: accent,
                    onTap: _addTextOverlay,
                  ),
                  const SizedBox(width: 8),
                  _ToolCircleButton(
                    icon: Icons.edit_rounded,
                    active: _isDrawingMode,
                    activeColor: accent,
                    onTap: () =>
                        setState(() => _isDrawingMode = !_isDrawingMode),
                  ),
                ],
              ),
            ),

            // Color Picker Strip (when drawing or text exists)
            if (_isDrawingMode || _overlayText != null)
              Positioned(
                right: 14,
                top: 80,
                child: Column(
                  children: _palette.map((color) {
                    final selected = _brushColor == color;
                    return GestureDetector(
                      onTap: () => setState(() => _brushColor = color),
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        width: selected ? 30 : 24,
                        height: selected ? 30 : 24,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected ? Colors.white : Colors.white54,
                            width: selected ? 3 : 1.5,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

            // Bottom Caption + Send Bar
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captionCtrl,
                      style: const TextStyle(color: Colors.white),
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: 'Add a caption...',
                        hintStyle: const TextStyle(color: Colors.white60),
                        filled: true,
                        fillColor: const Color(0xFF1F2C34).withValues(alpha: 0.92),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: accent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      onTap: _saving ? null : _exportAndSend,
                      customBorder: const CircleBorder(),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: _saving
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.send_rounded,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;

  const _ToolCircleButton({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? (activeColor ?? Colors.green)
          : Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _DoodlePainter extends CustomPainter {
  final List<_DrawStroke> strokes;
  _DoodlePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.length < 2) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final path = Path()
        ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (int i = 1; i < stroke.points.length; i++) {
        path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DoodlePainter oldDelegate) => true;
}
