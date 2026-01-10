import 'package:flutter/material.dart';
import 'dart:math' as math;

/// Represents a particle in the network animation.
class Particle {
  double x;
  double y;
  double vx;
  double vy;
  double radius;

  Particle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
  });
}

/// Custom painter that draws the network of connected particles.
class NetworkPainter extends CustomPainter {
  final List<Particle> particles;
  final double connectionDistance;
  final Color dotColor;
  final Color lineColor;

  NetworkPainter({
    required this.particles,
    required this.connectionDistance,
    required this.dotColor,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final dotPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Draw connections
    for (int i = 0; i < particles.length; i++) {
      for (int j = i + 1; j < particles.length; j++) {
        final dx = particles[i].x - particles[j].x;
        final dy = particles[i].y - particles[j].y;
        final distance = math.sqrt(dx * dx + dy * dy);

        if (distance < connectionDistance) {
          final opacity = (1 - distance / connectionDistance) * 0.5;
          linePaint.color = lineColor.withOpacity(opacity);
          canvas.drawLine(
            Offset(particles[i].x, particles[i].y),
            Offset(particles[j].x, particles[j].y),
            linePaint,
          );
        }
      }
    }

    // Draw particles
    for (final particle in particles) {
      canvas.drawCircle(
        Offset(particle.x, particle.y),
        particle.radius,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(NetworkPainter oldDelegate) => true;
}

/// A widget that displays an animated network background with floating
/// particles connected by lines.
///
/// This creates a constellation/network visualization effect that responds
/// to the current theme colors.
class NetworkBackground extends StatefulWidget {
  /// The child widget to display on top of the network animation.
  final Widget child;

  /// The number of particles to display.
  final int particleCount;

  /// The maximum distance at which particles will be connected by lines.
  final double connectionDistance;

  const NetworkBackground({
    super.key,
    required this.child,
    this.particleCount = 30,
    this.connectionDistance = 120,
  });

  @override
  State<NetworkBackground> createState() => _NetworkBackgroundState();
}

class _NetworkBackgroundState extends State<NetworkBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final List<Particle> _particles = [];
  final math.Random _random = math.Random();
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();

    _controller.addListener(_updateParticles);
  }

  void _initParticles(Size size) {
    if (_size == size && _particles.isNotEmpty) return;

    // If we have existing particles, scale their positions proportionally
    if (_particles.isNotEmpty && _size != Size.zero) {
      final scaleX = size.width / _size.width;
      final scaleY = size.height / _size.height;
      for (final particle in _particles) {
        particle.x *= scaleX;
        particle.y *= scaleY;
        // Clamp to new bounds
        particle.x = particle.x.clamp(0, size.width);
        particle.y = particle.y.clamp(0, size.height);
      }
      _size = size;
      return;
    }

    // First time initialization
    _size = size;
    _particles.clear();

    for (int i = 0; i < widget.particleCount; i++) {
      _particles.add(
        Particle(
          x: _random.nextDouble() * size.width,
          y: _random.nextDouble() * size.height,
          vx: (_random.nextDouble() - 0.5) * 0.5,
          vy: (_random.nextDouble() - 0.5) * 0.5,
          radius: _random.nextDouble() * 2 + 1.5,
        ),
      );
    }
  }

  void _updateParticles() {
    if (_size == Size.zero) return;

    for (final particle in _particles) {
      particle.x += particle.vx;
      particle.y += particle.vy;

      // Bounce off edges
      if (particle.x < 0 || particle.x > _size.width) {
        particle.vx = -particle.vx;
        particle.x = particle.x.clamp(0, _size.width);
      }
      if (particle.y < 0 || particle.y > _size.height) {
        particle.vy = -particle.vy;
        particle.y = particle.y.clamp(0, _size.height);
      }
    }

    setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _initParticles(size);

        return Stack(
          children: [
            CustomPaint(
              size: size,
              painter: NetworkPainter(
                particles: _particles,
                connectionDistance: widget.connectionDistance,
                dotColor: colorScheme.primary.withOpacity(0.4),
                lineColor: colorScheme.primary,
              ),
            ),
            widget.child,
          ],
        );
      },
    );
  }
}
