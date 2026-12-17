import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/metadata_service.dart';
import '../widgets/media_scanner_box.dart';
import '../widgets/terminal_result.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with SingleTickerProviderStateMixin {
  final MetadataService _metadataService = MetadataService();

  late final AnimationController _circleRevealController;

  String? _filePath;
  MediaKind? _mediaKind;
  MetadataResult? _result;
  bool _isScanning = false;
  bool _showBlackScreen = false;
  bool _circleDone = false;
  bool _copied = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _circleRevealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _circleDone = true);
        }
      });
  }

  @override
  void dispose() {
    _circleRevealController.dispose();
    super.dispose();
  }

  Future<void> _pickMedia(MediaKind kind) async {
    if (_isScanning) return;

    final picked = await FilePicker.pickFile(
      type: kind == MediaKind.photo ? FileType.image : FileType.video,
    );

    final path = picked?.path;
    if (path == null || path.isEmpty) return;

    setState(() {
      _filePath = path;
      _mediaKind = kind;
      _result = null;
      _errorMessage = null;
      _copied = false;
      _isScanning = true;
      _showBlackScreen = false;
      _circleDone = false;
      _circleRevealController.reset();
    });

    try {
      final results = await Future.wait<dynamic>([
        _metadataService.extract(filePath: path, kind: kind),
        Future<void>.delayed(const Duration(milliseconds: 1800)),
      ]);
      if (!mounted) return;
      final extracted = results[0] as MetadataResult;
      setState(() {
        _result = extracted;
        _isScanning = false;
        _showBlackScreen = true;
      });
      _circleRevealController.forward(from: 0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _errorMessage = 'SCAN ERROR: ${e.toString()}';
        _showBlackScreen = true;
      });
      _circleRevealController.forward(from: 0);
    }
  }

  void _resetToHome() {
    setState(() {
      _filePath = null;
      _mediaKind = null;
      _result = null;
      _errorMessage = null;
      _copied = false;
      _isScanning = false;
      _showBlackScreen = false;
      _circleDone = false;
      _circleRevealController.reset();
    });
  }

  Future<void> _copyResult() async {
    final result = _result;
    if (result == null) return;
    await Clipboard.setData(ClipboardData(text: result.toPrettyJson()));
    if (!mounted) return;
    setState(() => _copied = true);
    Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final resultText = _errorMessage ?? (_result?.toTerminalText() ?? '');
    final keyCount = _result?.dictionary.length ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF050507),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Main fox background image
          Image.asset(
            'assets/images/main_bg.png',
            fit: BoxFit.cover,
            alignment: Alignment.center,
          ),
          // Dark opacity overlay over background
          Container(
            color: Colors.black.withValues(alpha: 0.72),
          ),
          // Main foreground
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(),
                  Expanded(
                    child: _isScanning && _filePath != null && _mediaKind != null
                        ? Center(
                            child: MediaScannerBox(
                              filePath: _filePath!,
                              kind: _mediaKind!,
                              isScanning: true,
                            ),
                          )
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _GlassActionButton(
                                  label: 'VIDEO',
                                  onTap: () => _pickMedia(MediaKind.video),
                                ),
                                const SizedBox(height: 26),
                                _GlassActionButton(
                                  label: 'PHOTO',
                                  onTap: () => _pickMedia(MediaKind.photo),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
          // Expanding full-black circular reveal -> white dot-matrix result
          if (_showBlackScreen)
            AnimatedBuilder(
              animation: _circleRevealController,
              builder: (context, child) {
                final curved = Curves.easeInOutCubic.transform(
                  _circleRevealController.value,
                );
                return ClipPath(
                  clipper: _CircleRevealClipper(progress: curved),
                  child: child,
                );
              },
              child: TerminalResult(
                fullText: resultText,
                entryCount: keyCount,
                onCopy: _result != null ? _copyResult : null,
                onClose: _resetToHome,
                copied: _copied,
                startTyping: _circleDone,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Image.asset(
            'assets/images/logo_mb.png',
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(width: 14),
        const Text(
          'METABOOM',
          style: TextStyle(
            fontFamily: 'SpaceGrotesk',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: 3.0,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _GlassActionButton extends StatelessWidget {
  const _GlassActionButton({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 76,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.12),
                    Colors.black.withValues(alpha: 0.48),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.16),
                  width: 1.0,
                ),
              ),
              child: Text(
                label,
                style: const TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  fontSize: 16,
                  letterSpacing: 4.0,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleRevealClipper extends CustomClipper<Path> {
  _CircleRevealClipper({required this.progress});

  final double progress;

  @override
  Path getClip(Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final dx = size.width / 2;
    final dy = size.height / 2;
    final maxRadius = math.sqrt(dx * dx + dy * dy) + 8;
    final radius = maxRadius * progress;
    return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  @override
  bool shouldReclip(covariant _CircleRevealClipper oldClipper) {
    return oldClipper.progress != progress;
  }
}
