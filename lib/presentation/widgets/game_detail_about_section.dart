import 'package:flutter_html/flutter_html.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/game.dart';

class GameDetailAboutSection extends StatelessWidget {
  const GameDetailAboutSection({super.key, required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Transform.translate(
      offset: const Offset(0, -20),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'About',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Html(
              data: game.description ?? '<p>No description available.</p>',
              style: {
                'body': Style(
                  margin: Margins.zero,
                  padding: HtmlPaddings.zero,
                  fontSize: FontSize(textTheme.bodyLarge?.fontSize ?? 16),
                  color: colorScheme.onSurfaceVariant,
                  lineHeight: const LineHeight(1.6),
                ),
                'p': Style(margin: Margins.only(bottom: 12)),
                'a': Style(
                  color: colorScheme.primary,
                  textDecoration: TextDecoration.underline,
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}
