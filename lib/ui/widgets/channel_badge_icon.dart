import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Custom crisp branded badge icon for every marketplace & sales channel
/// (Amazon smile-arc, Flipkart blue/yellow, Meesho magenta, Myntra gradient,
/// Ajio charcoal, Coco Blue, Ommavtar.com, Aumira.in, Offline, & dynamic fallback).
/// 100% vector/Flutter-rendered — crisp on Windows, macOS, Android & iOS at any DPI.
class ChannelBadgeIcon extends StatelessWidget {
  final String channel;
  final double size;

  const ChannelBadgeIcon({
    super.key,
    required this.channel,
    this.size = 30,
  });

  static ({Color bg, Color fg, Color accent, String code, bool isAmazon, bool isOffline}) resolve(
    String raw,
  ) {
    final l = raw.trim().toLowerCase();
    if (l.contains('amazon')) {
      return (
        bg: const Color(0xFF1F2937),
        fg: Colors.white,
        accent: const Color(0xFFFF9900),
        code: 'a',
        isAmazon: true,
        isOffline: false,
      );
    }
    if (l.contains('flipkart')) {
      return (
        bg: const Color(0xFF2874F0),
        fg: const Color(0xFFFFE500),
        accent: const Color(0xFFFFE500),
        code: 'f',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('meesho')) {
      return (
        bg: const Color(0xFF9F2089),
        fg: Colors.white,
        accent: const Color(0xFFF472B6),
        code: 'm',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('myntra')) {
      return (
        bg: const Color(0xFFFF3F6C),
        fg: Colors.white,
        accent: const Color(0xFFFBBF24),
        code: 'M',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('ajio')) {
      return (
        bg: const Color(0xFF2C4152),
        fg: Colors.white,
        accent: const Color(0xFF38BDF8),
        code: 'AJ',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('coco')) {
      return (
        bg: const Color(0xFF0284C7),
        fg: Colors.white,
        accent: const Color(0xFF7DD3FC),
        code: 'CB',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('ommavtar')) {
      return (
        bg: AppColors.navyPrimary,
        fg: Colors.white,
        accent: const Color(0xFF60A5FA),
        code: 'OM',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('aumira')) {
      return (
        bg: const Color(0xFF7C3AED),
        fg: Colors.white,
        accent: const Color(0xFFC4B5FD),
        code: 'AU',
        isAmazon: false,
        isOffline: false,
      );
    }
    if (l.contains('offline')) {
      return (
        bg: const Color(0xFF15803D),
        fg: Colors.white,
        accent: const Color(0xFF86EFAC),
        code: 'OF',
        isAmazon: false,
        isOffline: true,
      );
    }
    final clean = raw.trim().toUpperCase();
    final initials = clean.length >= 2 ? clean.substring(0, 2) : (clean.isEmpty ? 'CH' : clean);
    return (
      bg: const Color(0xFF475569),
      fg: Colors.white,
      accent: const Color(0xFF94A3B8),
      code: initials,
      isAmazon: false,
      isOffline: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = resolve(channel);
    final isMyntra = channel.trim().toLowerCase().contains('myntra');

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isMyntra ? null : style.bg,
        gradient: isMyntra
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF3F6C), Color(0xFFF97316)],
              )
            : null,
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(color: style.accent.withValues(alpha: 0.45), width: 1),
      ),
      child: Center(
        child: style.isOffline
            ? Icon(Icons.storefront_rounded, size: size * 0.56, color: style.fg)
            : style.isAmazon
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'a',
                        style: TextStyle(
                          color: style.fg,
                          fontSize: size * 0.48,
                          fontWeight: FontWeight.w800,
                          height: 0.9,
                        ),
                      ),
                      CustomPaint(
                        size: Size(size * 0.54, size * 0.16),
                        painter: _SmileArcPainter(style.accent),
                      ),
                    ],
                  )
                : Text(
                    style.code,
                    style: TextStyle(
                      color: style.fg,
                      fontSize: style.code.length > 1 ? size * 0.36 : size * 0.50,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      height: 1.0,
                    ),
                  ),
      ),
    );
  }
}

class _SmileArcPainter extends CustomPainter {
  final Color color;
  _SmileArcPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(size.width * 0.1, size.height * 0.25)
      ..quadraticBezierTo(size.width * 0.5, size.height * 1.05, size.width * 0.9, size.height * 0.2);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SmileArcPainter oldDelegate) => oldDelegate.color != color;
}

