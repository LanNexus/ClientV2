import 'package:flutter/material.dart';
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

  _Catalogue() : super(GameDataSource(), GameStorageService(), ImageCacheService());

  @override
  bool get isOfflineMode => false;

  @override
  Future<List<Game>> getGames({bool fetchFromApi = true, bool offlineMode = false, bool installedOnly = false}) async =>
      List<Game>.from(games);
}

void main() {
  for (final layout in ['cards', 'list']) {
    for (final filter in ['all', 'platform']) {
      testWidgets('$filter $layout redraws same-ID updates without replacing the item state', (tester) async {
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
            find.byWidgetPredicate((widget) => widget is FaIcon && widget.icon == FontAwesomeIcons.steam.data),
            findsOneWidget,
          );
        }
        final originalCardState = layout == 'cards' ? tester.state(find.byType(GameCard)) : null;

        repository.games = [
          Game(id: 'one', name: 'Renamed game', type: 'steam', description: 'Updated', playScript: 'new-script'),
        ];
        bloc.add(const LoadGames(silent: true));
        await tester.pumpAndSettle();

        expect(find.textContaining('Original game'), findsNothing);
        expect(find.textContaining('Renamed game'), findsOneWidget);
        if (layout == 'cards') {
          expect(tester.state(find.byType(GameCard)), same(originalCardState));
          final card = tester.widget<GameCard>(find.byType(GameCard));
          expect(card.game.description, 'Updated');
          expect(card.game.playScript, 'new-script');
        }

        // A metadata-only update must not depend on renaming or reordering.
        repository.games = [
          Game(id: 'one', name: 'Renamed game', type: 'steam', playersOnline: ['player']),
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
      });
    }
  }
}
