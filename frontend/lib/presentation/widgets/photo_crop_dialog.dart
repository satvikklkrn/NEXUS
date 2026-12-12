import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class PhotoCropDialog extends StatefulWidget {
  const PhotoCropDialog({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<PhotoCropDialog> createState() => _PhotoCropDialogState();
}

class _PhotoCropDialogState extends State<PhotoCropDialog> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();
  double _scale = 1.0;
  bool _saving = false;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmCrop() async {
    setState(() => _saving = true);
    try {
      final boundary =
          _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop(widget.imageBytes);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      Navigator.of(context).pop(byteData?.buffer.asUint8List() ?? widget.imageBytes);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.imageBytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Crop & Adjust Photo'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Pinch, drag, or use the slider to adjust your circular profile photo.',
              style: TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            ClipOval(
              child: RepaintBoundary(
                key: _cropKey,
                child: SizedBox(
                  width: 220,
                  height: 220,
                  child: InteractiveViewer(
                    transformationController: _transformCtrl,
                    minScale: 0.8,
                    maxScale: 3.5,
                    child: Image.memory(
                      widget.imageBytes,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.zoom_out, size: 18),
                Expanded(
                  child: Slider(
                    value: _scale,
                    min: 1.0,
                    max: 3.0,
                    onChanged: (v) {
                      setState(() {
                        _scale = v;
                        _transformCtrl.value = Matrix4.identity()..scale(v);
                      });
                    },
                  ),
                ),
                const Icon(Icons.zoom_in, size: 18),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _confirmCrop,
          child: Text(_saving ? 'Processing...' : 'Save Photo'),
        ),
      ],
    );
  }
}

