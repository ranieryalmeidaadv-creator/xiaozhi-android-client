import 'package:flutter/material.dart';

enum JoseMood {
  idle,
  listening,
  thinking,
  searching,
  speaking,
  happy,
  sad,
  confused,
  sleepy,
  love,
  error,
  disconnected,
}

class PixelAvatar extends StatefulWidget {
  final JoseMood mood;
  final double size;

  const PixelAvatar({
    super.key,
    required this.mood,
    this.size = 260,
  });

  @override
  State<PixelAvatar> createState() => _PixelAvatarState();
}

class _PixelAvatarState extends State<PixelAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _semanticLabel {
    switch (widget.mood) {
      case JoseMood.listening:
        return 'José está ouvindo';
      case JoseMood.thinking:
        return 'José está pensando';
      case JoseMood.searching:
        return 'José está buscando na internet';
      case JoseMood.speaking:
        return 'José está falando';
      case JoseMood.happy:
        return 'José está feliz';
      case JoseMood.sad:
        return 'José está triste';
      case JoseMood.confused:
        return 'José está confuso';
      case JoseMood.sleepy:
        return 'José está sonolento';
      case JoseMood.love:
        return 'José está com carinho';
      case JoseMood.error:
        return 'José teve um problema';
      case JoseMood.disconnected:
        return 'José está desconectado';
      case JoseMood.idle:
        return 'José está tranquilo';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _semanticLabel,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF163C38), Color(0xFF0B1E20)],
          ),
          border: Border.all(
            color: const Color(0xFF39E6D0).withOpacity(0.35),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF39E6D0).withOpacity(0.12),
              blurRadius: 24,
              spreadRadius: 4,
            ),
          ],
        ),
        child: ClipOval(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                painter: _JosePainter(
                  mood: widget.mood,
                  t: _controller.value,
                ),
                child: const SizedBox.expand(),
              );
            },
          ),
        ),
      ),
    );
  }
}

class JoseStatusBubble extends StatefulWidget {
  final String text;
  final JoseMood mood;

  const JoseStatusBubble({
    super.key,
    required this.text,
    required this.mood,
  });

  @override
  State<JoseStatusBubble> createState() => _JoseStatusBubbleState();
}

class _JoseStatusBubbleState extends State<JoseStatusBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  IconData get _icon {
    switch (widget.mood) {
      case JoseMood.listening:
        return Icons.hearing;
      case JoseMood.thinking:
        return Icons.psychology;
      case JoseMood.searching:
        return Icons.search;
      case JoseMood.speaking:
        return Icons.record_voice_over;
      case JoseMood.happy:
        return Icons.sentiment_satisfied_alt;
      case JoseMood.sad:
        return Icons.sentiment_dissatisfied;
      case JoseMood.confused:
        return Icons.help_outline;
      case JoseMood.sleepy:
        return Icons.bedtime;
      case JoseMood.love:
        return Icons.favorite;
      case JoseMood.error:
        return Icons.error_outline;
      case JoseMood.disconnected:
        return Icons.wifi_off;
      case JoseMood.idle:
        return Icons.chat_bubble_outline;
    }
  }

  bool get _animateDots =>
      widget.mood == JoseMood.thinking ||
      widget.mood == JoseMood.searching ||
      widget.mood == JoseMood.speaking;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final base = widget.text.replaceAll(RegExp(r'\.+$'), '').trim();
          final dots = _animateDots
              ? '.' * (1 + (_controller.value * 3).floor() % 3)
              : '';
          return Container(
            constraints: const BoxConstraints(maxWidth: 168),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7E8),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1B2A28), width: 2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.24),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_icon, size: 17, color: const Color(0xFF1B6F5E)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$base$dots',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF23302D),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _JosePainter extends CustomPainter {
  final JoseMood mood;
  final double t;

  _JosePainter({required this.mood, required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    // Grade 32x32: mais espaço para olhos, sobrancelhas e boca.
    final p = size.shortestSide / 32.0;
    void px(double x, double y, double w, double h, Color color) {
      final paint = Paint()
        ..color = color
        ..isAntiAlias = false;
      canvas.drawRect(Rect.fromLTWH(x * p, y * p, w * p, h * p), paint);
    }

    final disconnected = mood == JoseMood.disconnected;
    final fur = disconnected ? const Color(0xFF6D6D6D) : const Color(0xFF8B5A2B);
    final furDark =
        disconnected ? const Color(0xFF4A4A4A) : const Color(0xFF5C3A1E);
    final furLight =
        disconnected ? const Color(0xFFBDBDBD) : const Color(0xFFD9B38C);
    final scarf = disconnected ? const Color(0xFF4D4D4D) : const Color(0xFF1B7F3A);
    final tech = disconnected ? const Color(0xFF777777) : const Color(0xFF39E6D0);
    final dark = const Color(0xFF17110B);
    final blush = const Color(0xFFE88A8A);
    final pink = const Color(0xFFFF6F91);

    // Sombra.
    px(6, 29, 20, 2, Colors.black.withOpacity(0.22));

    // Corpo e patas.
    px(8, 19, 16, 9, fur);
    px(9, 26, 4, 3, furDark);
    px(19, 26, 4, 3, furDark);
    px(11, 20, 10, 5, furLight);

    // Orelhas. Tristes/sonolentas ficam caídas.
    final droopy = mood == JoseMood.sad || mood == JoseMood.sleepy;
    final earY = droopy ? 6.0 : 4.0;
    px(7, earY, 4, 5, fur);
    px(21, earY, 4, 5, fur);
    px(8, earY + 1, 2, 3, furDark);
    px(22, earY + 1, 2, 3, furDark);

    // Cabeça e topete.
    px(6, 7, 20, 14, fur);
    px(15, 6, 2, 1, furDark);
    px(14, 5, 4, 1, furDark);

    // Focinho.
    px(11, 14, 10, 6, furLight);
    px(14, 16, 4, 2, furDark);

    // Faixa tecnológica fina na testa, sem cobrir os olhos.
    if (!disconnected) {
      px(12, 7.2, 8, 0.6, tech.withOpacity(0.5));
      px(25, 9, 2, 3, tech.withOpacity(0.9));
      px(26, 10, 1, 1, dark);
    }

    _paintEyes(canvas, px, mood, t, dark, furDark, pink);
    _paintBrows(px, mood, furDark);
    _paintMouth(px, mood, t, dark, furDark);

    // Bochechas.
    if (mood == JoseMood.happy ||
        mood == JoseMood.love ||
        mood == JoseMood.listening) {
      px(8, 15, 2, 1, blush.withOpacity(0.8));
      px(22, 15, 2, 1, blush.withOpacity(0.8));
    }

    // Cachecol do Palmeiras.
    px(7, 20, 18, 2, scarf);
    px(23, 21, 4, 2, scarf);
    px(7, 20, 3, 2, const Color(0xFFB8F5C8));

    // Detalhes tecnológicos no corpo.
    px(9, 24, 1, 1, tech.withOpacity(0.8));
    px(22, 24, 1, 1, tech.withOpacity(0.8));
    px(13, 22.2, 6, 0.6, tech.withOpacity(0.55));

    _paintExtras(px, mood, t, tech, blush, pink, dark);

    // Ondas de escuta/fala.
    if (mood == JoseMood.listening) {
      final glow = 0.4 + 0.3 * (1 - t);
      px(3, 12, 1, 5, tech.withOpacity(glow));
      px(28, 12, 1, 5, tech.withOpacity(glow));
    } else if (mood == JoseMood.speaking) {
      final wave = (t * 4).floor() % 3;
      px(3, 14, 1, 1.0 + wave, tech.withOpacity(0.5));
      px(28, 14, 1, 1.0 + wave, tech.withOpacity(0.5));
    }
  }

  void _paintEyes(
    Canvas canvas,
    void Function(double, double, double, double, Color) px,
    JoseMood mood,
    double t,
    Color dark,
    Color furDark,
    Color pink,
  ) {
    const leftX = 9.0;
    const rightX = 20.0;
    const eyeY = 10.0;
    const eyeW = 3.0;
    const eyeH = 3.2;

    bool closed = mood == JoseMood.happy || mood == JoseMood.sleepy;
    if (mood == JoseMood.idle && t > 0.94) closed = true;

    if (mood == JoseMood.error) {
      for (final x in [leftX, rightX]) {
        px(x, eyeY, 1, 1, dark);
        px(x + 1, eyeY + 1, 1, 1, dark);
        px(x + 2, eyeY + 2, 1, 1, dark);
        px(x + 2, eyeY, 1, 1, dark);
        px(x + 1, eyeY + 1, 1, 1, dark);
        px(x, eyeY + 2, 1, 1, dark);
      }
      return;
    }

    if (mood == JoseMood.love) {
      for (final x in [leftX, rightX]) {
        px(x + 0.5, eyeY + 0.5, 1, 1, pink);
        px(x + 1.5, eyeY - 0.2, 1, 1, pink);
        px(x + 2.5, eyeY + 0.5, 1, 1, pink);
        px(x + 1.5, eyeY + 1.5, 1, 1, pink);
      }
      return;
    }

    if (closed) {
      for (final x in [leftX, rightX]) {
        px(x, eyeY + 1.4, eyeW, 0.9, dark);
        if (mood == JoseMood.happy) {
          px(x, eyeY + 0.6, 0.8, 0.8, dark);
          px(x + 2.2, eyeY + 0.6, 0.8, 0.8, dark);
        }
      }
      return;
    }

    if (mood == JoseMood.confused) {
      // Olho esquerdo apertado, direito aberto.
      px(leftX, eyeY + 1.3, eyeW, 0.9, dark);
      px(rightX, eyeY, eyeW, eyeH, const Color(0xFFF7F1E3));
      px(rightX + 1.1, eyeY + 0.9, 1.1, 1.4, dark);
      px(rightX + 1.3, eyeY + 1.1, 0.5, 0.5, Colors.white);
      return;
    }

    if (mood == JoseMood.sad) {
      for (final x in [leftX, rightX]) {
        px(x, eyeY, eyeW, eyeH, const Color(0xFFF7F1E3));
        px(x + 0.8, eyeY + 1.4, 1.4, 1.4, dark);
        px(x, eyeY, eyeW, 1.0, furDark);
      }
      return;
    }

    // Olhos abertos; no pensamento, pupilas sobem.
    final pupilY = mood == JoseMood.thinking ? eyeY + 0.2 : eyeY + 1.0;
    final lookX = mood == JoseMood.searching ? 0.6 : 0.0;
    for (final x in [leftX, rightX]) {
      px(x, eyeY, eyeW, eyeH, const Color(0xFFF7F1E3));
      px(x + 0.8 + lookX, pupilY, 1.4, 1.5, dark);
      px(x + 1.0 + lookX, pupilY + 0.2, 0.5, 0.5, Colors.white);
    }
  }

  void _paintBrows(
    void Function(double, double, double, double, Color) px,
    JoseMood mood,
    Color furDark,
  ) {
    if (mood == JoseMood.happy || mood == JoseMood.love) {
      px(9, 8.2, 3, 0.8, furDark);
      px(20, 8.2, 3, 0.8, furDark);
      return;
    }
    if (mood == JoseMood.sad) {
      px(9, 9.0, 3, 0.8, furDark);
      px(20, 9.0, 3, 0.8, furDark);
      px(9, 9.6, 1, 0.7, furDark);
      px(22, 9.6, 1, 0.7, furDark);
      return;
    }
    if (mood == JoseMood.thinking) {
      px(9, 8.0, 3, 0.8, furDark);
      px(20, 7.5, 3, 0.8, furDark);
      return;
    }
    if (mood == JoseMood.confused) {
      px(9, 8.8, 3, 0.8, furDark);
      px(20, 7.8, 3, 0.8, furDark);
      return;
    }
    if (mood == JoseMood.error) {
      px(9, 8.4, 3, 0.8, furDark);
      px(20, 8.4, 3, 0.8, furDark);
      return;
    }
    px(9, 8.5, 3, 0.8, furDark);
    px(20, 8.5, 3, 0.8, furDark);
  }

  void _paintMouth(
    void Function(double, double, double, double, Color) px,
    JoseMood mood,
    double t,
    Color dark,
    Color furDark,
  ) {
    final y = 18.0;
    if (mood == JoseMood.speaking) {
      final open = t < 0.5 ? 2.0 : 1.0;
      px(13.5, y - 0.5, 5, open, dark);
      px(14.5, y + 0.8, 3, 0.6, const Color(0xFFCC6B6B));
      return;
    }
    if (mood == JoseMood.happy || mood == JoseMood.love) {
      px(13, y, 6, 0.8, dark);
      px(12.4, y - 0.7, 0.9, 0.9, dark);
      px(18.7, y - 0.7, 0.9, 0.9, dark);
      return;
    }
    if (mood == JoseMood.sad) {
      px(13, y + 0.4, 6, 0.8, dark);
      px(12.4, y - 0.2, 0.9, 0.9, dark);
      px(18.7, y - 0.2, 0.9, 0.9, dark);
      return;
    }
    if (mood == JoseMood.confused) {
      px(13, y, 2, 0.8, dark);
      px(15, y - 0.5, 2, 0.8, dark);
      px(17, y, 2, 0.8, dark);
      return;
    }
    if (mood == JoseMood.sleepy) {
      px(15, y, 2, 0.8, furDark);
      return;
    }
    if (mood == JoseMood.error) {
      px(15, y - 0.2, 2, 1.4, dark);
      return;
    }
    px(14, y, 4, 0.8, furDark);
  }

  void _paintExtras(
    void Function(double, double, double, double, Color) px,
    JoseMood mood,
    double t,
    Color tech,
    Color blush,
    Color pink,
    Color dark,
  ) {
    if (mood == JoseMood.thinking) {
      final bounce = t < 0.5 ? 1.0 : 0.0;
      px(25, 3.5 + bounce, 1.5, 1.5, tech);
      px(27, 1.8 + bounce, 1.0, 1.0, tech.withOpacity(0.8));
      px(28.8, 0.6 + bounce, 0.7, 0.7, tech.withOpacity(0.5));
      return;
    }
    if (mood == JoseMood.searching) {
      // Lupa pixelada.
      px(25, 2, 3, 1, tech);
      px(24, 3, 1, 3, tech);
      px(28, 3, 1, 3, tech);
      px(25, 6, 3, 1, tech);
      px(28, 7, 2, 1, tech);
      return;
    }
    if (mood == JoseMood.sleepy) {
      px(25, 3, 3, 1, tech);
      px(26, 4, 1, 1, tech);
      px(27, 5, 3, 1, tech);
      return;
    }
    if (mood == JoseMood.love) {
      px(27, 2, 1.5, 1.5, pink);
      px(28.5, 1, 1.5, 1.5, pink);
      px(28, 3, 1.5, 1.5, pink);
      return;
    }
    if (mood == JoseMood.error) {
      px(27, 4, 1.2, 2, const Color(0xFF7FD8FF));
      px(27.3, 6.5, 0.7, 0.7, const Color(0xFF7FD8FF));
      return;
    }
    if (mood == JoseMood.sad) {
      final tearY = 14 + (t * 3);
      px(11.5, tearY, 1, 1.4, const Color(0xFF7FD8FF).withOpacity(0.8));
      return;
    }
    if (mood == JoseMood.happy) {
      final twinkle = t < 0.5 ? 1.0 : 0.0;
      px(26, 3 + twinkle, 1, 1, tech);
      px(28, 5 - twinkle, 0.8, 0.8, tech.withOpacity(0.7));
      px(24, 9, 0.8, 0.8, tech.withOpacity(0.5));
    }
  }

  @override
  bool shouldRepaint(covariant _JosePainter oldDelegate) {
    return oldDelegate.mood != mood || oldDelegate.t != t;
  }
}
