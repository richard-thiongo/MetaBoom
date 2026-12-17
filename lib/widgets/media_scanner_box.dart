import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/metadata_service.dart';

class MediaScannerBox extends StatefulWidget {
  const MediaScannerBox({
    super.key,
    required this.filePath,
    required this.kind,
    required this.isScanning,
  });

  final String filePath;
  final MediaKind kind;
  final bool isScanning;

  @override
  State<MediaScannerBox> createState() => _MediaScannerBoxState();
}

class _MediaScannerBoxState extends State<MediaScannerBox>
    with SingleTickerProviderStateMixin {
  static const Color _primaryRed = Color(0xFFFF1600);

  late final AnimationController _scanController;
  VideoPlayerController? _videoController;
  String? _loadedVideoPath;

  @override
  void initState() {
    super.initState();
    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _syncScanningAnimation();
    _syncVideoController();
  }

  @override
  void didUpdateWidget(covariant MediaScannerBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isScanning != widget.isScanning) {
      _syncScanningAnimation();
    }
    if (oldWidget.filePath != widget.filePath || oldWidget.kind != widget.kind) {
      _syncVideoController();
    }
  }

  void _syncScanningAnimation() {
    if (widget.isScanning) {
      _scanController.repeat(reverse: true);
    } else {
      _scanController.stop();
      _scanController.value = 0;
    }
  }

  Future<void> _syncVideoController() async {
    if (widget.kind != MediaKind.video) {
      await _disposeVideo();
      return;
    }
    if (_loadedVideoPath == widget.filePath && _videoController != null) return;

    await _disposeVideo();
    _loadedVideoPath = widget.filePath;

    final controller = VideoPlayerController.file(File(widget.filePath));
    _videoController = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0);
      await controller.play();
      if (mounted) setState(() {});
    } catch (_) {
      // Keep placeholder if video preview cannot be initialized.
    }
  }

  Future<void> _disposeVideo() async {
    _loadedVideoPath = null;
    final old = _videoController;
    _videoController = null;
    if (old != null) {
      await old.dispose();
    }
  }

  @override
  void dispose() {
    _scanController.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Colors.black.withValues(alpha: 0.72)),
            _buildMediaPreview(),
            if (widget.isScanning)
              AnimatedBuilder(
                animation: _scanController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _ScanOverlayPainter(
                      progress: _scanController.value,
                      accent: _primaryRed,
                    ),
                  );
                },
              )
            else
              CustomPaint(
                painter: _CornerFramePainter(
                  color: _primaryRed.withValues(alpha: 0.8),
                ),
              ),
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  widget.isScanning ? 'SCANNING' : 'READY',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.8,
                    fontWeight: FontWeight.w600,
                    color: widget.isScanning ? _primaryRed : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaPreview() {
    if (widget.kind == MediaKind.photo) {
      return Image.file(
        File(widget.filePath),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Center(
          child: Text(
            'PHOTO',
            style: TextStyle(
              color: Colors.white54,
              fontSize: 13,
              letterSpacing: 2,
            ),
          ),
        ),
      );
    }

    final controller = _videoController;
    if (controller != null && controller.value.isInitialized) {
      return FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      );
    }

    return const Center(
      child: Text(
        'VIDEO',
        style: TextStyle(
          color: Colors.white60,
          fontSize: 13,
          letterSpacing: 2.2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ScanOverlayPainter extends CustomPainter {
  _ScanOverlayPainter({required this.progress, required this.accent});

  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 0.7;

    const step = 30.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final beamY = (size.height - 10) * progress + 5;

    final trailRect = Rect.fromLTWH(
      0,
      (beamY - 46).clamp(0, size.height),
      size.width,
      46,
    );
    final trailPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accent.withValues(alpha: 0.0),
          accent.withValues(alpha: 0.36),
        ],
      ).createShader(trailRect);
    canvas.drawRect(trailRect, trailPaint);

    final glowPaint = Paint()
      ..color = accent.withValues(alpha: 0.8)
      ..strokeWidth = 6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawLine(Offset(0, beamY), Offset(size.width, beamY), glowPaint);

    final corePaint = Paint()
      ..color = const Color(0xFFFF6E61)
      ..strokeWidth = 2.2;
    canvas.drawLine(Offset(0, beamY), Offset(size.width, beamY), corePaint);

    _CornerFramePainter(color: accent).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _ScanOverlayPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.accent != accent;
  }
}

class _CornerFramePainter extends CustomPainter {
  _CornerFramePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke;

    const len = 20.0;
    const pad = 12.0;

    canvas.drawPath(
      Path()
        ..moveTo(pad, pad + len)
        ..lineTo(pad, pad)
        ..lineTo(pad + len, pad),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - pad - len, pad)
        ..lineTo(size.width - pad, pad)
        ..lineTo(size.width - pad, pad + len),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(pad, size.height - pad - len)
        ..lineTo(pad, size.height - pad)
        ..lineTo(pad + len, size.height - pad),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - pad - len, size.height - pad)
        ..lineTo(size.width - pad, size.height - pad)
        ..lineTo(size.width - pad, size.height - pad - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CornerFramePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
