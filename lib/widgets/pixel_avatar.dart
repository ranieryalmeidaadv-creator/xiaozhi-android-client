import 'package:flutter/material.dart';

enum JoseMood { idle, listening, thinking, speaking, disconnected }

class PixelAvatar extends StatefulWidget {
  final JoseMood mood;
  final double size;

  const PixelAvatar({
    super.key,
    required this.mood,
    this.size = 210,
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

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'José, a capivara assistente',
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

class _JosePainter extends CustomPainter {
  final JoseMood mood;
  final double t;

  _JosePainter({required this.mood, required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    final p = size.shortestSide / 24.0;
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

    // Sombra/contorno pixelado.
    px(4, 21, 16, 2, Colors.black.withOpacity(0.22));

    // Corpo e patas.
    px(6, 14, 12, 7, fur);
    px(7, 19, 3, 3, furDark);
    px(14, 19, 3, 3, furDark);
    px(8, 15, 8, 4, furLight);

    // Cabeça e orelhas.
    px(4, 5, 16, 11, fur);
    px(5, 3, 3, 4, fur);
    px(16, 3, 3, 4, fur);
    px(6, 4, 1, 1, furDark);
    px(17, 4, 1, 1, furDark);

    // Focinho.
    px(8, 10, 8, 5, furLight);
    px(10, 12, 4, 2, furDark);

    // Olhos e visor tecnológico.
    final blink = mood == JoseMood.idle && t > 0.93;
    final eyeHeight = blink ? 0.8 : 1.8;
    final eyeY = mood == JoseMood.thinking ? 7.1 : 8.0;
    if (disconnected) {
      px(7, 8.3, 2.2, 0.7, furDark);
      px(14, 8.3, 2.2, 0.7, furDark);
    } else {
      px(7, eyeY, 2.2, eyeHeight, const Color(0xFF17110B));
      px(14, eyeY, 2.2, eyeHeight, const Color(0xFF17110B));
      px(7.5, eyeY, 0.7, 0.7, Colors.white.withOpacity(0.8));
      px(14.5, eyeY, 0.7, 0.7, Colors.white.withOpacity(0.8));
    }

    // Faixa/visor ciano sobre os olhos, estilo tecnológico.
    if (!disconnected) {
      px(6, 7.0, 12, 1.0, tech.withOpacity(0.28));
      px(6, 7.0, 1.5, 1.0, tech);
      px(16.5, 7.0, 1.5, 1.0, tech);
    }

    // Cachecol do Palmeiras.
    px(5, 15.2, 14, 1.7, scarf);
    px(17, 16.4, 3, 1.2, scarf);
    px(5, 15.2, 2, 1.7, const Color(0xFFB8F5C8));

    // Detalhes tecnológicos no corpo.
    px(7, 17, 1, 1, tech.withOpacity(0.8));
    px(16, 17, 1, 1, tech.withOpacity(0.8));
    px(10, 16.2, 4, 0.6, tech.withOpacity(0.55));

    // Boca: fala abre e fecha.
    if (mood == JoseMood.speaking) {
      final open = t < 0.5 ? 2.0 : 1.0;
      px(10.5, 13.1, 3, open, const Color(0xFF4A2A16));
    } else {
      px(10.5, 13.2, 3, 0.8, furDark);
    }

    // Indicador de escuta.
    if (mood == JoseMood.listening) {
      final glow = 0.45 + 0.25 * (1 - t);
      px(2, 9, 1, 4, tech.withOpacity(glow));
      px(21, 9, 1, 4, tech.withOpacity(glow));
    }

    // Balões de pensamento.
    if (mood == JoseMood.thinking) {
      final bounce = (t < 0.5 ? 1.0 : 0.0);
      px(19, 3.0 + bounce, 1.5, 1.5, tech);
      px(21, 1.0 + bounce, 1.0, 1.0, tech.withOpacity(0.75));
      px(21.8, 0.2 + bounce, 0.7, 0.7, tech.withOpacity(0.5));
    }

    // Ondas de voz quando fala.
    if (mood == JoseMood.speaking) {
      final wave = (t * 4).floor() % 3;
      px(2, 12, 1, 1.0 + wave, tech.withOpacity(0.45));
      px(21, 12, 1, 1.0 + wave, tech.withOpacity(0.45));
    }
  }

  @override
  bool shouldRepaint(covariant _JosePainter oldDelegate) {
    return oldDelegate.mood != mood || oldDelegate.t != t;
  }
}
