import 'dart:ui';

import 'package:flutter/material.dart';

class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF081F2A), Color(0xFF103C46), Color(0xFF112A40)],
      ),
    ),
    child: Stack(
      children: [
        const Positioned(
          top: -100,
          right: -60,
          child: _BlurOrb(color: Color(0x6636D6B0), size: 280),
        ),
        const Positioned(
          bottom: -130,
          left: -80,
          child: _BlurOrb(color: Color(0x553C8DDA), size: 340),
        ),
        Positioned.fill(child: child),
      ],
    ),
  );
}

class _BlurOrb extends StatelessWidget {
  const _BlurOrb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: 70, sigmaY: 70),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    ),
  );
}

class GlassPanel extends StatefulWidget {
  const GlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(24),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  State<GlassPanel> createState() => _GlassPanelState();
}

class _GlassPanelState extends State<GlassPanel> {
  Offset _pointer = Offset.zero;
  Size _size = Size.zero;
  bool _hovered = false;

  Alignment get _highlightAlignment => Alignment(
    _size.width == 0 ? 0 : (_pointer.dx / _size.width * 2) - 1,
    _size.height == 0 ? 0 : (_pointer.dy / _size.height * 2) - 1,
  );

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.basic,
    onEnter: (_) => setState(() => _hovered = true),
    onHover: (event) => setState(() {
      _hovered = true;
      _pointer = event.localPosition;
    }),
    onExit: (_) => setState(() => _hovered = false),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: LayoutBuilder(
          builder: (context, constraints) {
            _size = Size(
              constraints.maxWidth,
              constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            );
            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              decoration: BoxDecoration(
                color: const Color(0xCCFFFFFF),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: _hovered ? const Color(0xBFFFFFFF) : const Color(0x66FFFFFF),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: _hovered ? 0.22 : 0.14),
                    blurRadius: _hovered ? 34 : 24,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: _hovered ? 1 : 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: _highlightAlignment,
                            radius: 1.1,
                            colors: [
                              const Color(0x553ACCB0),
                              Colors.white.withValues(alpha: 0.02),
                              Colors.transparent,
                            ],
                            stops: const [0, 0.5, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(padding: widget.padding, child: widget.child),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

class CursorInteractive extends StatefulWidget {
  const CursorInteractive({
    required this.child,
    this.enabled = true,
    super.key,
  });

  final Widget child;
  final bool enabled;

  @override
  State<CursorInteractive> createState() => _CursorInteractiveState();
}

class _CursorInteractiveState extends State<CursorInteractive> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: AnimatedScale(
      duration: const Duration(milliseconds: 140),
      scale: _hovered && widget.enabled ? 1.025 : 1,
      child: widget.child,
    ),
  );
}
