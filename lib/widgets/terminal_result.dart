import 'dart:async';

import 'package:flutter/material.dart';

class TerminalResult extends StatefulWidget {
  const TerminalResult({
    super.key,
    required this.fullText,
    required this.entryCount,
    required this.onCopy,
    required this.onClose,
    required this.copied,
    this.startTyping = true,
  });

  final String fullText;
  final int entryCount;
  final VoidCallback? onCopy;
  final VoidCallback onClose;
  final bool copied;
  final bool startTyping;

  @override
  State<TerminalResult> createState() => _TerminalResultState();
}

class _TerminalResultState extends State<TerminalResult> {
  static const Color _primaryRed = Color(0xFFFF1600);

  final ScrollController _scrollController = ScrollController();
  Timer? _typeTimer;
  Timer? _cursorTimer;

  int _visibleChars = 0;
  bool _showCursor = true;

  @override
  void initState() {
    super.initState();
    _cursorTimer = Timer.periodic(const Duration(milliseconds: 480), (_) {
      if (!mounted) return;
      setState(() => _showCursor = !_showCursor);
    });
    _startTypingIfNeeded();
  }

  @override
  void didUpdateWidget(covariant TerminalResult oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fullText != widget.fullText ||
        oldWidget.startTyping != widget.startTyping) {
      _startTypingIfNeeded();
    }
  }

  void _startTypingIfNeeded() {
    _typeTimer?.cancel();

    if (!widget.startTyping || widget.fullText.isEmpty) {
      setState(() => _visibleChars = 0);
      return;
    }

    setState(() => _visibleChars = 0);
    final total = widget.fullText.length;
    final charsPerTick = total > 1400 ? 7 : (total > 600 ? 4 : 2);

    _typeTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_visibleChars >= total) {
        timer.cancel();
        return;
      }
      setState(() {
        _visibleChars = (_visibleChars + charsPerTick).clamp(0, total);
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _typeTimer?.cancel();
    _cursorTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typedText = widget.startTyping && widget.fullText.isNotEmpty
        ? widget.fullText.substring(
            0,
            _visibleChars.clamp(0, widget.fullText.length),
          )
        : '';

    const resultTextStyle = TextStyle(
      fontFamily: 'SpaceGrotesk',
      fontSize: 16,
      height: 1.7,
      letterSpacing: 0.4,
      fontWeight: FontWeight.w500,
      color: Colors.white,
    );

    return Container(
      color: Colors.black,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '${widget.entryCount} FIELDS',
                    style: const TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontSize: 12,
                      letterSpacing: 2.0,
                      fontWeight: FontWeight.w600,
                      color: Colors.white54,
                    ),
                  ),
                  const Spacer(),
                  if (widget.onCopy != null)
                    GestureDetector(
                      onTap: widget.onCopy,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Text(
                          widget.copied ? 'COPIED' : 'COPY',
                          style: TextStyle(
                            fontFamily: 'SpaceGrotesk',
                            fontSize: 12,
                            letterSpacing: 1.8,
                            fontWeight: FontWeight.w600,
                            color: widget.copied
                                ? Colors.white
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: widget.onClose,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _primaryRed.withValues(alpha: 0.85),
                          width: 1.2,
                        ),
                      ),
                      child: const Text(
                        'DONE',
                        style: TextStyle(
                          fontFamily: 'SpaceGrotesk',
                          fontSize: 11,
                          letterSpacing: 1.8,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  child: widget.startTyping
                      ? SelectableText(
                          '$typedText${_showCursor ? '_' : ''}',
                          style: resultTextStyle,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
