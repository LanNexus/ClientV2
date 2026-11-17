import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lannexus/data/datasources/game_datasource.dart';
import 'package:lannexus/data/repositories/game_repository_impl.dart';
import 'package:lannexus/data/services/app_settings_service.dart';
import 'package:lannexus/data/services/game_storage_service.dart';
import 'package:lannexus/data/services/image_cache_service.dart';
import 'package:lannexus/domain/entities/game.dart';
import 'package:lannexus/presentation/bloc/game/game_bloc.dart';
import 'package:lannexus/presentation/bloc/game/game_event.dart';
import 'package:lannexus/presentation/pages/dashboard_page.dart';
import 'package:lannexus/presentation/widgets/game_card.dart';

class _Catalogue extends GameRepositoryImpl {
  List<Game> games = [Game(id: 'one', name: 'Original game', type: 'steam')];

  _Catalogue()
    : super(GameDataSource(), GameStorageService(), ImageCacheService());

  @override
  bool get isOfflineMode => false;

  @override
  Future<List<Game>> getGames({
    bool fetchFromApi = true,
    bool offlineMode = false,
    bool installedOnly = false,
  }) async => List<Game>.from(games);
}

void main() {
  testWidgets('carousel uses the mouse wheel instead of mouse dragging', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettingsService();
    await settings.setShowInstalledOnly(false);
    await settings.setDashboardLayoutMode('carousel');
    await settings.setDashboardLibraryFilter('platform');
    final repository = _Catalogue()
      ..games = [
        for (final type in ['steam', 'epic'])
          for (var index = 0; index < 12; index++)
            Game(id: '$type-$index', name: '$type game $index', type: type),
      ];
    final bloc = GameBloc(repository);
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: BlocProvider.value(
          value: bloc,
          child: const Scaffold(body: DashboardPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final carousel = find.byKey(const ValueKey('group-carousel-Steam'));
    final controller = tester.widget<CarouselView>(carousel).controller!;
    final scrollbar = find.ancestor(
      of: carousel,
      matching: find.byWidgetPredicate(
        (widget) => widget is Scrollbar && widget.controller == controller,
      ),
    );
    expect(scrollbar, findsOneWidget);
    expect(tester.widget<Scrollbar>(scrollbar).thumbVisibility, isTrue);
    final carouselView = tester.widget<CarouselView>(carousel);
    expect(
      carouselView.flexWeights!.first,
      lessThan(carouselView.flexWeights![1]),
    );
    expect(
      carouselView.flexWeights!.last,
      lessThan(carouselView.flexWeights![1]),
    );
    final outerScroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('source-list-platform')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final location = tester.getTopLeft(carousel) + const Offset(250, 10);

    Future<void> scroll(double delta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: location, scrollDelta: Offset(0, delta)),
      );
      await tester.pumpAndSettle();
    }

    await scroll(120);
    expect(controller.offset, greaterThan(0));
    expect(outerScroll.position.pixels, 0);
    await scroll(-120);
    expect(controller.offset, 0);

    controller.jumpTo(500);
    await tester.pumpAndSettle();
    final cards = find.descendant(
      of: carousel,
      matching: find.byType(GameCard),
    );
    final widths = cards
        .evaluate()
        .map((element) => tester.getSize(find.byWidget(element.widget)).width)
        .where((width) => width > 1)
        .toList();
    final widest = widths.reduce((a, b) => a > b ? a : b);
    expect(widths.first, lessThan(widest * 0.7));
    expect(widths.last, lessThan(widest * 0.7));
    expect(widest, greaterThan(150));
    controller.jumpTo(0);
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: location);
    await mouse.down(location);
    await mouse.moveBy(const Offset(-200, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    await mouse.removePointer();

    final thumbLocation = tester.getBottomLeft(carousel) + const Offset(30, -4);
    final scrollbarMouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await scrollbarMouse.addPointer(location: thumbLocation);
    await scrollbarMouse.down(thumbLocation);
    await scrollbarMouse.moveBy(const Offset(100, 0));
    await scrollbarMouse.up();
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    await scrollbarMouse.removePointer();
    controller.jumpTo(0);
    await tester.pumpAndSettle();

    await tester.dragFrom(location, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));

    for (
      var index = 0;
      index < 30 && outerScroll.position.pixels == 0;
      index++
    ) {
      await scroll(120);
    }
    expect(outerScroll.position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (layout, filter, edge) in [
    ('cards', 'all', 'left'),
    ('cards', 'all', 'right'),
    ('cards', 'platform', 'left'),
    ('cards', 'platform', 'right'),
    ('carousel', 'platform', 'left'),
  ]) {
    testWidgets('$filter $layout leaves room for $edge card hover growth', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final settings = AppSettingsService();
      await settings.setShowInstalledOnly(false);
      await settings.setDashboardLayoutMode(layout);
      await settings.setDashboardLibraryFilter(filter);
      final repository = _Catalogue();
      if (layout == 'cards') {
        repository.games = List.generate(
          4,
          (index) => Game(id: '$index', name: 'Game $index', type: 'steam'),
        );
      }
      final bloc = GameBloc(repository);
      addTearDown(bloc.close);
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: bloc,
            child: const Scaffold(body: DashboardPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cards = find.byType(GameCard);
      final card = edge == 'right' ? cards.last : cards.first;
      final transform = find
          .descendant(of: card, matching: find.byType(Transform))
          .first;
      final before = tester.getRect(transform);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(card));
      await tester.pumpAndSettle();

      final box = tester.renderObject<RenderTransform>(transform).child!;
      final topLeft = box.localToGlobal(Offset.zero);
      final bottomRight = box.localToGlobal(
        Offset(box.size.width, box.size.height),
      );
      expect(bottomRight.dx - topLeft.dx, greaterThan(before.width));
      expect(topLeft.dy, lessThan(before.top));

      if (layout == 'carousel') {
        final viewport = tester.getRect(find.byType(CarouselView));
        expect(topLeft.dy, greaterThan(viewport.top));
        expect(bottomRight.dy, lessThan(viewport.bottom));
        expect(tester.getSize(card).height, 270);
        final itemPadding = tester.widget<Padding>(
          find.ancestor(of: card, matching: find.byType(Padding)).first,
        );
        expect(itemPadding.padding.resolve(TextDirection.ltr).horizontal, 0);
      } else {
        final grid = tester.widget<GridView>(find.byType(GridView));
        expect(grid.clipBehavior, Clip.none);
        final viewport = tester.getRect(find.byType(GridView));
        expect(topLeft.dx, greaterThan(viewport.left));
        expect(bottomRight.dx, lessThan(viewport.right));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithMaxCrossAxisExtent;
        expect(delegate.mainAxisSpacing, 16);
        expect(grid.padding!.resolve(TextDirection.ltr).horizontal, 64);
      }
      if (filter == 'platform') {
        final outerScroll = tester.widget<SingleChildScrollView>(
          find.byKey(const ValueKey('source-list-platform')),
        );
        expect(
          outerScroll.padding!.resolve(TextDirection.ltr).horizontal,
          layout == 'cards' ? 0 : 32,
        );
        final sectionAnimation = tester.widget<AnimatedSize>(
          find.ancestor(of: card, matching: find.byType(AnimatedSize)).first,
        );
        expect(sectionAnimation.clipBehavior, Clip.none);
      }
      expect(tester.takeException(), isNull);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final layout in ['cards', 'list']) {
    for (final filter in ['all', 'platform']) {
      testWidgets(
        '$filter $layout redraws same-ID updates without replacing the item state',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final settings = AppSettingsService();
          await settings.setShowInstalledOnly(false);
          await settings.setDashboardLayoutMode(layout);
          await settings.setDashboardLibraryFilter(filter);
          final repository = _Catalogue();
          final bloc = GameBloc(repository);
          addTearDown(bloc.close);
          await tester.pumpWidget(
            MaterialApp(
              home: BlocProvider.value(
                value: bloc,
                child: const Scaffold(body: DashboardPage()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Original game'), findsOneWidget);
          if (layout == 'cards') {
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is FaIcon &&
                    widget.icon == FontAwesomeIcons.steam.data,
              ),
              findsOneWidget,
            );
          }
          final originalCardState = layout == 'cards'
              ? tester.state(find.byType(GameCard))
              : null;

          repository.games = [
            Game(
              id: 'one',
              name: 'Renamed game',
              type: 'steam',
              description: 'Updated',
              playScript: 'new-script',
            ),
          ];
          bloc.add(const LoadGames(silent: true));
          await tester.pumpAndSettle();

          expect(find.textContaining('Original game'), findsNothing);
          expect(find.textContaining('Renamed game'), findsOneWidget);
          if (layout == 'cards') {
            expect(
              tester.state(find.byType(GameCard)),
              same(originalCardState),
            );
            final card = tester.widget<GameCard>(find.byType(GameCard));
            expect(card.game.description, 'Updated');
            expect(card.game.playScript, 'new-script');
          }

          // A metadata-only update must not depend on renaming or reordering.
          repository.games = [
            Game(
              id: 'one',
              name: 'Renamed game',
              type: 'steam',
              playersOnline: ['player'],
            ),
          ];
          bloc.add(const LoadGames(silent: true));
          await tester.pumpAndSettle();
          if (layout == 'cards') {
            final card = tester.widget<GameCard>(find.byType(GameCard));
            expect(card.game.playersOnline, ['player']);
            expect(card.game.description, isNull);
            expect(card.game.playScript, isNull);
          } else {
            expect(find.textContaining('1 online'), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
