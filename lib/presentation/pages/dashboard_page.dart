import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../data/services/app_settings_service.dart';
import '../../domain/entities/game.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import '../bloc/game/game_state.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/game_card.dart';
import '../widgets/server_booting_dialog.dart';
import '../../core/utils/app_notification_service.dart';
import '../../core/utils/platform_section_state_store.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _AnimatedGameGrid extends StatefulWidget {
  final List<Game> games;
  final Widget Function(
    BuildContext context,
    Game game,
    Animation<double> animation,
  )
  itemBuilder;
  final SliverGridDelegate gridDelegate;
  final EdgeInsetsGeometry padding;
  final ScrollPhysics? physics;

  const _AnimatedGameGrid({
    required this.games,
    required this.itemBuilder,
    required this.gridDelegate,
    this.padding = EdgeInsets.zero,
    this.physics,
    super.key,
  });

  @override
  State<_AnimatedGameGrid> createState() => _AnimatedGameGridState();
}

class _MoveSnapshot {
  final int oldIndex;
  final int newIndex;
  final int oldColumnCount;
  final double oldTileWidth;
  final double oldTileHeight;
  final double oldCrossSpacing;
  final double oldMainSpacing;

  const _MoveSnapshot({
    required this.oldIndex,
    required this.newIndex,
    required this.oldColumnCount,
    required this.oldTileWidth,
    required this.oldTileHeight,
    required this.oldCrossSpacing,
    required this.oldMainSpacing,
  });
}

class _ListMoveSnapshot {
  final int oldIndex;
  final int newIndex;

  const _ListMoveSnapshot({required this.oldIndex, required this.newIndex});
}

class _AnimatedGameList extends StatefulWidget {
  final List<Game> games;
  final Widget Function(BuildContext context, Game game) itemBuilder;
  final EdgeInsetsGeometry padding;
  final ScrollPhysics? physics;
  final bool shrinkWrap;
  final double separatorHeight;

  const _AnimatedGameList({
    required this.games,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
    this.physics,
    this.shrinkWrap = false,
    this.separatorHeight = 4,
    super.key,
  });

  @override
  State<_AnimatedGameList> createState() => _AnimatedGameListState();
}

class _AnimatedGameListState extends State<_AnimatedGameList> {
  static const double _estimatedRowHeight = 42;

  late List<Game> _items;
  final Map<String, _ListMoveSnapshot> _moveSnapshotsById = {};
  final Map<String, int> _moveRevisionById = {};
  final Map<String, int> _insertRevisionById = {};
  final Map<String, double> _moveStartDyByKey = {};
  final Set<String> _pendingMoveDiscardKeys = {};
  int _moveRevision = 0;

  @override
  void initState() {
    super.initState();
    _items = List<Game>.from(widget.games);
  }

  String _gameIdentity(Game game) {
    final id = game.id.trim();
    if (id.isNotEmpty) {
      return 'id:$id';
    }

    final gameId = (game.gameID ?? '').trim();
    if (gameId.isNotEmpty) {
      return 'game-id:$gameId';
    }

    final normalizedName = game.name.trim().toLowerCase();
    final normalizedType = (game.type ?? '').trim().toLowerCase();
    final normalizedInstallPath = (game.installPath ?? '').trim().toLowerCase();
    return 'fallback:$normalizedName|$normalizedType|$normalizedInstallPath';
  }

  @override
  void didUpdateWidget(covariant _AnimatedGameList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSignature = oldWidget.games.map(_gameIdentity).join('|');
    final newSignature = widget.games.map(_gameIdentity).join('|');
    if (oldWidget.games.length != widget.games.length ||
        oldSignature != newSignature) {
      _syncItems(widget.games);
    } else {
      _items = List<Game>.from(widget.games);
    }
  }

  void _syncItems(List<Game> nextGames) {
    final currentGames = List<Game>.from(_items);
    final currentIdentities = currentGames.map(_gameIdentity).toList();
    final nextIdentities = nextGames.map(_gameIdentity).toList();

    final hasCurrentDuplicateIds =
        currentIdentities.toSet().length != currentIdentities.length;
    final hasNextDuplicateIds =
        nextIdentities.toSet().length != nextIdentities.length;

    if (hasCurrentDuplicateIds || hasNextDuplicateIds) {
      _moveRevision++;
      _moveSnapshotsById.clear();
      _moveRevisionById.clear();
      _insertRevisionById.clear();
      _moveStartDyByKey.clear();
      _pendingMoveDiscardKeys.clear();
      if (!mounted) return;
      setState(() {
        _items = List<Game>.from(nextGames);
      });
      return;
    }

    final previousIndexById = <String, int>{
      for (int i = 0; i < currentGames.length; i++)
        _gameIdentity(currentGames[i]): i,
    };

    _moveRevision++;
    _moveSnapshotsById.clear();
    _insertRevisionById.clear();
    _moveStartDyByKey.clear();

    final nextIds = nextGames.map(_gameIdentity).toSet();

    for (int i = 0; i < nextGames.length; i++) {
      final game = nextGames[i];
      final gameId = _gameIdentity(game);
      final previousIndex = previousIndexById[gameId];
      if (previousIndex == null) {
        _insertRevisionById[gameId] = _moveRevision;
        continue;
      }
      if (previousIndex == i) continue;

      _moveSnapshotsById[gameId] = _ListMoveSnapshot(
        oldIndex: previousIndex,
        newIndex: i,
      );
      _moveRevisionById[gameId] = _moveRevision;
    }

    _moveRevisionById.removeWhere((gameId, _) => !nextIds.contains(gameId));
    _insertRevisionById.removeWhere((gameId, _) => !nextIds.contains(gameId));

    if (!mounted) return;
    setState(() {
      _items = List<Game>.from(nextGames);
    });
  }

  String _moveKey(String gameId, int revision) => '$gameId-$revision';

  void _completeMoveAnimation(String gameId, int revision) {
    if (!mounted || _moveRevisionById[gameId] != revision) {
      return;
    }

    setState(() {
      _moveRevisionById.remove(gameId);
      _moveSnapshotsById.remove(gameId);
      _moveStartDyByKey.remove(_moveKey(gameId, revision));
    });
  }

  void _scheduleDiscardMoveAnimation(String gameId, int revision) {
    final moveKey = _moveKey(gameId, revision);
    if (_pendingMoveDiscardKeys.contains(moveKey)) {
      return;
    }

    _pendingMoveDiscardKeys.add(moveKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingMoveDiscardKeys.remove(moveKey);
      if (!mounted || _moveRevisionById[gameId] != revision) {
        return;
      }

      setState(() {
        _moveRevisionById.remove(gameId);
        _moveSnapshotsById.remove(gameId);
        _moveStartDyByKey.remove(moveKey);
      });
    });
  }

  void _completeInsertAnimation(String gameId, int revision) {
    if (!mounted || _insertRevisionById[gameId] != revision) {
      return;
    }

    setState(() {
      _insertRevisionById.remove(gameId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final rowStep = _estimatedRowHeight + widget.separatorHeight;

    return ListView.separated(
      padding: widget.padding,
      physics: widget.physics,
      shrinkWrap: widget.shrinkWrap,
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final game = _items[index];
        final gameIdentity = _gameIdentity(game);

        Widget child = KeyedSubtree(
          key: ValueKey(gameIdentity),
          child: widget.itemBuilder(context, game),
        );

        final moveSnapshot = _moveSnapshotsById[gameIdentity];
        final moveRevision = _moveRevisionById[gameIdentity];
        final isCurrentMove = moveRevision == _moveRevision;
        if (moveSnapshot != null && isCurrentMove && moveRevision != null) {
          final pixelDy =
              (moveSnapshot.oldIndex - moveSnapshot.newIndex) * rowStep;
          final moveCacheKey = _moveKey(gameIdentity, moveRevision);
          final maxReasonableDy = rowStep * (_items.length + 1);
          final offsetLooksInvalid = pixelDy.abs() > maxReasonableDy;

          if (!offsetLooksInvalid && pixelDy != 0) {
            final moveStartDy = _moveStartDyByKey[moveCacheKey] ?? pixelDy;
            _moveStartDyByKey[moveCacheKey] = moveStartDy;

            child = TweenAnimationBuilder<double>(
              key: ValueKey('list-move-$gameIdentity-$moveRevision'),
              tween: Tween(begin: moveStartDy, end: 0),
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeInOutCubic,
              onEnd: () => _completeMoveAnimation(gameIdentity, moveRevision),
              child: child,
              builder: (context, value, child) {
                return Transform.translate(
                  offset: Offset(0, value),
                  child: child,
                );
              },
            );
          } else {
            _scheduleDiscardMoveAnimation(gameIdentity, moveRevision);
          }
        }

        final insertRevision = _insertRevisionById[gameIdentity];
        final isNewlyInserted = insertRevision == _moveRevision;
        if (isNewlyInserted && insertRevision != null) {
          child = TweenAnimationBuilder<Offset>(
            key: ValueKey('list-insert-$gameIdentity-$insertRevision'),
            tween: Tween(begin: const Offset(0, 0.08), end: Offset.zero),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            onEnd: () => _completeInsertAnimation(gameIdentity, insertRevision),
            child: child,
            builder: (context, value, child) {
              return FractionalTranslation(translation: value, child: child);
            },
          );
        }

        return child;
      },
      separatorBuilder: (_, _) => SizedBox(height: widget.separatorHeight),
    );
  }
}

class _AnimatedFlatGameList extends StatefulWidget {
  final List<Game> games;
  final Widget Function(BuildContext context, Game game) itemBuilder;
  final EdgeInsetsGeometry padding;
  final double separatorHeight;

  const _AnimatedFlatGameList({
    required this.games,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
    this.separatorHeight = 4,
    super.key,
  });

  @override
  State<_AnimatedFlatGameList> createState() => _AnimatedFlatGameListState();
}

class _AnimatedFlatGameListState extends State<_AnimatedFlatGameList> {
  final GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();
  late List<Game> _items;

  @override
  void initState() {
    super.initState();
    _items = List<Game>.from(widget.games);
  }

  String _gameIdentity(Game game) {
    final id = game.id.trim();
    if (id.isNotEmpty) {
      return 'id:$id';
    }

    final gameId = (game.gameID ?? '').trim();
    if (gameId.isNotEmpty) {
      return 'game-id:$gameId';
    }

    final normalizedName = game.name.trim().toLowerCase();
    final normalizedType = (game.type ?? '').trim().toLowerCase();
    final normalizedInstallPath = (game.installPath ?? '').trim().toLowerCase();
    return 'fallback:$normalizedName|$normalizedType|$normalizedInstallPath';
  }

  @override
  void didUpdateWidget(covariant _AnimatedFlatGameList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSignature = oldWidget.games.map(_gameIdentity).join('|');
    final newSignature = widget.games.map(_gameIdentity).join('|');
    if (oldWidget.games.length != widget.games.length ||
        oldSignature != newSignature) {
      _syncItems(widget.games);
    } else {
      _items = List<Game>.from(widget.games);
    }
  }

  void _syncItems(List<Game> nextGames) {
    final nextIds = nextGames.map(_gameIdentity).toSet();

    for (int i = _items.length - 1; i >= 0; i--) {
      final removed = _items[i];
      if (nextIds.contains(_gameIdentity(removed))) {
        continue;
      }

      _items.removeAt(i);
      _listKey.currentState?.removeItem(
        i,
        (context, animation) => _buildAnimatedRow(context, removed, animation),
        duration: const Duration(milliseconds: 350),
      );
    }

    for (int i = 0; i < nextGames.length; i++) {
      final next = nextGames[i];
      final nextId = _gameIdentity(next);

      if (i < _items.length && _gameIdentity(_items[i]) == nextId) {
        _items[i] = next;
        continue;
      }

      final existingIndex = _items.indexWhere(
        (game) => _gameIdentity(game) == nextId,
      );
      if (existingIndex != -1) {
        final moved = _items.removeAt(existingIndex);
        _listKey.currentState?.removeItem(
          existingIndex,
          (context, animation) => _buildAnimatedRow(context, moved, animation),
          duration: const Duration(milliseconds: 350),
        );

        _items.insert(i, next);
        _listKey.currentState?.insertItem(
          i,
          duration: const Duration(milliseconds: 350),
        );
        continue;
      }

      _items.insert(i, next);
      _listKey.currentState?.insertItem(
        i,
        duration: const Duration(milliseconds: 350),
      );
    }

    if (!mounted) return;
    setState(() {});
  }

  Widget _buildAnimatedRow(
    BuildContext context,
    Game game,
    Animation<double> animation,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );

    return SizeTransition(
      sizeFactor: curved,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: curved,
        child: Padding(
          padding: EdgeInsets.only(bottom: widget.separatorHeight),
          child: widget.itemBuilder(context, game),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedList(
      key: _listKey,
      initialItemCount: _items.length,
      padding: widget.padding,
      itemBuilder: (context, index, animation) {
        final game = _items[index];
        return _buildAnimatedRow(context, game, animation);
      },
    );
  }
}

class _PlatformSectionData {
  final String id;
  final String title;
  final List<Game> games;

  const _PlatformSectionData({
    required this.id,
    required this.title,
    required this.games,
  });
}

class _AnimatedPlatformSectionList extends StatefulWidget {
  final List<_PlatformSectionData> sections;
  final Widget Function(String title, List<Game> games) sectionBuilder;

  const _AnimatedPlatformSectionList({
    required this.sections,
    required this.sectionBuilder,
  });

  @override
  State<_AnimatedPlatformSectionList> createState() =>
      _AnimatedPlatformSectionListState();
}

class _AnimatedPlatformSectionListState
    extends State<_AnimatedPlatformSectionList> {
  final GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();
  late List<_PlatformSectionData> _sections;

  @override
  void initState() {
    super.initState();
    _sections = List<_PlatformSectionData>.from(widget.sections);
  }

  @override
  void didUpdateWidget(covariant _AnimatedPlatformSectionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSections(widget.sections);
  }

  void _syncSections(List<_PlatformSectionData> nextSections) {
    final nextIds = nextSections.map((section) => section.id).toSet();

    for (int i = _sections.length - 1; i >= 0; i--) {
      final removed = _sections[i];
      if (nextIds.contains(removed.id)) {
        continue;
      }

      _sections.removeAt(i);
      _listKey.currentState?.removeItem(
        i,
        (context, animation) => _buildAnimatedSection(removed, animation),
        duration: const Duration(milliseconds: 350),
      );
    }

    for (int i = 0; i < nextSections.length; i++) {
      final next = nextSections[i];
      if (i < _sections.length && _sections[i].id == next.id) {
        _sections[i] = next;
        continue;
      }

      final existingIndex = _sections.indexWhere(
        (section) => section.id == next.id,
      );
      if (existingIndex != -1) {
        _sections.removeAt(existingIndex);
        _sections.insert(i, next);
        continue;
      }

      _sections.insert(i, next);
      _listKey.currentState?.insertItem(
        i,
        duration: const Duration(milliseconds: 350),
      );
    }

    if (!mounted) return;
    setState(() {});
  }

  Widget _buildAnimatedSection(
    _PlatformSectionData section,
    Animation<double> animation,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );

    return SizeTransition(
      sizeFactor: curved,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: curved,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: widget.sectionBuilder(section.title, section.games),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedList(
      key: _listKey,
      initialItemCount: _sections.length,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (context, index, animation) {
        final section = _sections[index];
        return _buildAnimatedSection(section, animation);
      },
    );
  }
}

class _AnimatedGameGridState extends State<_AnimatedGameGrid> {
  late List<Game> _items;
  final Map<String, _MoveSnapshot> _moveSnapshotsById = {};
  final Map<String, int> _moveRevisionById = {};
  final Map<String, int> _insertRevisionById = {};
  final Map<String, Offset> _moveStartOffsetByKey = {};
  final Set<String> _pendingMoveDiscardKeys = {};
  int _moveRevision = 0;
  int _lastColumnCount = 1;
  double _lastTileWidth = 0;
  double _lastTileHeight = 0;
  double _lastCrossSpacing = 0;
  double _lastMainSpacing = 0;

  @override
  void initState() {
    super.initState();
    _items = List<Game>.from(widget.games);
  }

  String _gameIdentity(Game game) {
    final id = game.id.trim();
    if (id.isNotEmpty) {
      return 'id:$id';
    }

    final gameId = (game.gameID ?? '').trim();
    if (gameId.isNotEmpty) {
      return 'game-id:$gameId';
    }

    // Fallback identity for malformed records that miss ids.
    final normalizedName = game.name.trim().toLowerCase();
    final normalizedType = (game.type ?? '').trim().toLowerCase();
    final normalizedInstallPath = (game.installPath ?? '').trim().toLowerCase();
    return 'fallback:$normalizedName|$normalizedType|$normalizedInstallPath';
  }

  @override
  void didUpdateWidget(covariant _AnimatedGameGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSignature = oldWidget.games.map(_gameIdentity).join('|');
    final newSignature = widget.games.map(_gameIdentity).join('|');
    if (oldWidget.games.length != widget.games.length ||
        oldSignature != newSignature) {
      _syncItems(widget.games);
    } else {
      _items = List<Game>.from(widget.games);
    }
  }

  void _syncItems(List<Game> nextGames) {
    final currentGames = List<Game>.from(_items);
    final currentIdentities = currentGames.map(_gameIdentity).toList();
    final nextIdentities = nextGames.map(_gameIdentity).toList();

    final hasCurrentDuplicateIds =
        currentIdentities.toSet().length != currentIdentities.length;
    final hasNextDuplicateIds =
        nextIdentities.toSet().length != nextIdentities.length;

    // Duplicate identities make index mapping ambiguous; avoid animating moves
    // in that case so cards never get assigned the wrong origin slot.
    if (hasCurrentDuplicateIds || hasNextDuplicateIds) {
      _moveRevision++;
      _moveSnapshotsById.clear();
      _moveRevisionById.clear();
      _insertRevisionById.clear();
      _moveStartOffsetByKey.clear();
      _pendingMoveDiscardKeys.clear();

      if (!mounted) return;
      setState(() {
        _items = List<Game>.from(nextGames);
      });
      return;
    }

    final previousIndexById = <String, int>{
      for (int i = 0; i < currentGames.length; i++)
        _gameIdentity(currentGames[i]): i,
    };

    _moveRevision++;
    _moveSnapshotsById.clear();
    _insertRevisionById.clear();
    _moveStartOffsetByKey.clear();

    final nextIds = nextGames.map(_gameIdentity).toSet();

    for (int i = 0; i < nextGames.length; i++) {
      final game = nextGames[i];
      final gameId = _gameIdentity(game);
      final previousIndex = previousIndexById[gameId];
      if (previousIndex == null) {
        _insertRevisionById[gameId] = _moveRevision;
        continue;
      }
      if (previousIndex == i) continue;

      if (_lastTileWidth > 0 && _lastTileHeight > 0) {
        _moveSnapshotsById[gameId] = _MoveSnapshot(
          oldIndex: previousIndex,
          newIndex: i,
          oldColumnCount: _lastColumnCount <= 0 ? 1 : _lastColumnCount,
          oldTileWidth: _lastTileWidth,
          oldTileHeight: _lastTileHeight,
          oldCrossSpacing: _lastCrossSpacing,
          oldMainSpacing: _lastMainSpacing,
        );
      }
      _moveRevisionById[gameId] = _moveRevision;
    }

    _moveRevisionById.removeWhere((gameId, _) => !nextIds.contains(gameId));
    _insertRevisionById.removeWhere((gameId, _) => !nextIds.contains(gameId));

    if (!mounted) return;
    setState(() {
      _items = List<Game>.from(nextGames);
    });
  }

  String _moveKey(String gameId, int revision) => '$gameId-$revision';

  void _completeMoveAnimation(String gameId, int revision) {
    if (!mounted || _moveRevisionById[gameId] != revision) {
      return;
    }

    setState(() {
      _moveRevisionById.remove(gameId);
      _moveSnapshotsById.remove(gameId);
      _moveStartOffsetByKey.remove(_moveKey(gameId, revision));
    });
  }

  void _scheduleDiscardMoveAnimation(String gameId, int revision) {
    final moveKey = _moveKey(gameId, revision);
    if (_pendingMoveDiscardKeys.contains(moveKey)) {
      return;
    }

    _pendingMoveDiscardKeys.add(moveKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingMoveDiscardKeys.remove(moveKey);
      if (!mounted || _moveRevisionById[gameId] != revision) {
        return;
      }

      setState(() {
        _moveRevisionById.remove(gameId);
        _moveSnapshotsById.remove(gameId);
        _moveStartOffsetByKey.remove(moveKey);
      });
    });
  }

  void _completeInsertAnimation(String gameId, int revision) {
    if (!mounted || _insertRevisionById[gameId] != revision) {
      return;
    }

    setState(() {
      _insertRevisionById.remove(gameId);
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final resolvedPadding = widget.padding.resolve(
          Directionality.of(context),
        );
        final contentWidth = math.max(
          0.0,
          constraints.maxWidth - resolvedPadding.horizontal,
        );

        final delegate = widget.gridDelegate;
        double crossSpacing = 0;
        double mainSpacing = 0;
        double tileWidth = contentWidth;
        double tileHeight = contentWidth;

        if (delegate is SliverGridDelegateWithMaxCrossAxisExtent) {
          crossSpacing = delegate.crossAxisSpacing;
          mainSpacing = delegate.mainAxisSpacing;

          final availableWidth = contentWidth;
          final maxExtent = delegate.maxCrossAxisExtent;
          if (availableWidth <= 0) {
            _lastColumnCount = 1;
            tileWidth = 0;
            tileHeight = 0;
          } else {
            _lastColumnCount = math.max(
              1,
              (availableWidth / (maxExtent + crossSpacing)).ceil(),
            );

            tileWidth =
                (availableWidth - (_lastColumnCount - 1) * crossSpacing) /
                _lastColumnCount;
            tileHeight = tileWidth / delegate.childAspectRatio;
          }
        }

        _lastTileWidth = tileWidth;
        _lastTileHeight = tileHeight;
        _lastCrossSpacing = crossSpacing;
        _lastMainSpacing = mainSpacing;

        return GridView.builder(
          clipBehavior: Clip.none,
          padding: widget.padding,
          gridDelegate: widget.gridDelegate,
          physics: widget.physics,
          itemCount: _items.length,
          itemBuilder: (context, index) {
            final game = _items[index];
            final gameIdentity = _gameIdentity(game);

            Widget child = KeyedSubtree(
              key: ValueKey(gameIdentity),
              child: widget.itemBuilder(
                context,
                game,
                const AlwaysStoppedAnimation<double>(1),
              ),
            );

            final moveSnapshot = _moveSnapshotsById[gameIdentity];
            final moveRevision = _moveRevisionById[gameIdentity];
            final isCurrentMove = moveRevision == _moveRevision;
            if (moveSnapshot != null && isCurrentMove && moveRevision != null) {
              final oldColumns = moveSnapshot.oldColumnCount <= 0
                  ? 1
                  : moveSnapshot.oldColumnCount;
              final newColumns = _lastColumnCount <= 0 ? 1 : _lastColumnCount;

              final oldRow = moveSnapshot.oldIndex ~/ oldColumns;
              final oldCol = moveSnapshot.oldIndex % oldColumns;
              final newRow = moveSnapshot.newIndex ~/ newColumns;
              final newCol = moveSnapshot.newIndex % newColumns;

              final oldX =
                  oldCol *
                  (moveSnapshot.oldTileWidth + moveSnapshot.oldCrossSpacing);
              final oldY =
                  oldRow *
                  (moveSnapshot.oldTileHeight + moveSnapshot.oldMainSpacing);
              final newX = newCol * (tileWidth + crossSpacing);
              final newY = newRow * (tileHeight + mainSpacing);

              final pixelOffset = Offset(oldX - newX, oldY - newY);
              final moveCacheKey = _moveKey(gameIdentity, moveRevision);
              final columnsChanged = oldColumns != newColumns;
              final oldGridWidth =
                  oldColumns * moveSnapshot.oldTileWidth +
                  math.max(0, oldColumns - 1) * moveSnapshot.oldCrossSpacing;
              final newGridWidth =
                  newColumns * tileWidth +
                  math.max(0, newColumns - 1) * crossSpacing;
              final maxReasonableDx =
                  math.max(oldGridWidth, newGridWidth) * 1.05;

              final rowDelta = (oldRow - newRow).abs();
              final rowStep = math.max(
                moveSnapshot.oldTileHeight + moveSnapshot.oldMainSpacing,
                tileHeight + mainSpacing,
              );
              final maxReasonableDy = rowStep * math.max(1, rowDelta + 1) * 1.1;

              final offsetLooksInvalid =
                  pixelOffset.dx.abs() > maxReasonableDx ||
                  pixelOffset.dy.abs() > maxReasonableDy;

              if (!columnsChanged &&
                  !offsetLooksInvalid &&
                  pixelOffset != Offset.zero) {
                final moveStartOffset =
                    _moveStartOffsetByKey[moveCacheKey] ?? pixelOffset;
                _moveStartOffsetByKey[moveCacheKey] = moveStartOffset;

                child = TweenAnimationBuilder<Offset>(
                  key: ValueKey('move-$gameIdentity-$moveRevision'),
                  tween: Tween(begin: moveStartOffset, end: Offset.zero),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeInOutCubic,
                  onEnd: () =>
                      _completeMoveAnimation(gameIdentity, moveRevision),
                  child: child,
                  builder: (context, value, child) {
                    return Transform.translate(offset: value, child: child);
                  },
                );
              } else {
                _scheduleDiscardMoveAnimation(gameIdentity, moveRevision);
              }
            }

            final insertRevision = _insertRevisionById[gameIdentity];
            final isNewlyInserted = insertRevision == _moveRevision;
            if (isNewlyInserted && insertRevision != null) {
              child = TweenAnimationBuilder<Offset>(
                key: ValueKey('insert-$gameIdentity-$insertRevision'),
                tween: Tween(begin: const Offset(0, 0.12), end: Offset.zero),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                onEnd: () =>
                    _completeInsertAnimation(gameIdentity, insertRevision),
                child: child,
                builder: (context, value, child) {
                  return FractionalTranslation(
                    translation: value,
                    child: child,
                  );
                },
              );
            }

            return child;
          },
        );
      },
    );
  }
}

enum GameLibraryFilter { all, platform, readyToPlay, lastPlayed }

enum GameLayoutMode { cards, list, carousel }

class _DashboardPageState extends State<DashboardPage> {
  final AppSettingsService _settingsService = AppSettingsService();
  final TextEditingController _searchController = TextEditingController();
  List<Game> _games = [];
  Timer? _sessionCheckTimer;
  Timer? _searchDebounceTimer;
  final Set<String> _launchingGames = {};
  final Set<String> _stoppingGames = {};
  String _searchQuery = '';
  GameLibraryFilter _selectedFilter = GameLibraryFilter.platform;
  GameLayoutMode _selectedLayoutMode = GameLayoutMode.cards;
  final Map<String, bool> _sectionExpandedState = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _loadSectionExpansionState();
    _loadDashboardLayoutMode();
    _loadDashboardLibraryFilter();

    // Trigger load games when dashboard is opened
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<GameBloc>().add(LoadGames(context: context));
    });

    // Start periodic check for session changes (every 2 seconds)
    _sessionCheckTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) {
        setState(() {
          // This will rebuild the GameCards with updated isRunning state
        });
      }
    });
  }

  Future<void> _loadSectionExpansionState() async {
    final loadedStates = await PlatformSectionStateStore.loadStates();
    if (!mounted) return;
    setState(() {
      _sectionExpandedState.addAll(loadedStates);
    });
  }

  Future<void> _toggleSectionState(String sectionId, bool nextExpanded) async {
    setState(() {
      _sectionExpandedState[sectionId] = nextExpanded;
    });
    await PlatformSectionStateStore.updateState(sectionId, nextExpanded);
  }

  @override
  void dispose() {
    _sessionCheckTimer?.cancel();
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;

      final currentNormalized = _searchQuery.trim().toLowerCase();
      final nextNormalized = value.trim().toLowerCase();
      if (currentNormalized == nextNormalized) {
        return;
      }

      setState(() {
        _searchQuery = value;
      });
    });
  }

  Future<void> _loadDashboardLayoutMode() async {
    final modeValue = await _settingsService.getDashboardLayoutMode();
    final mode = _dashboardLayoutModeFromValue(modeValue);
    if (!mounted || _selectedLayoutMode == mode) return;

    setState(() {
      _selectedLayoutMode = mode;
    });
  }

  Future<void> _loadDashboardLibraryFilter() async {
    final filterValue = await _settingsService.getDashboardLibraryFilter();
    final filter = _dashboardLibraryFilterFromValue(filterValue);
    if (!mounted || _selectedFilter == filter) return;

    setState(() {
      _selectedFilter = filter;
    });
  }

  GameLayoutMode _dashboardLayoutModeFromValue(String value) {
    switch (value) {
      case 'list':
        return GameLayoutMode.list;
      case 'carousel':
        return GameLayoutMode.carousel;
      case 'cards':
      default:
        return GameLayoutMode.cards;
    }
  }

  Future<void> _updateLayoutMode(GameLayoutMode mode) async {
    if (_selectedLayoutMode == mode) return;

    setState(() {
      _selectedLayoutMode = mode;
    });
    await _settingsService.setDashboardLayoutMode(
      _dashboardLayoutModeToValue(mode),
    );
  }

  GameLibraryFilter _dashboardLibraryFilterFromValue(String value) {
    switch (value) {
      case 'all':
        return GameLibraryFilter.all;
      case 'readyToPlay':
        return GameLibraryFilter.readyToPlay;
      case 'lastPlayed':
        return GameLibraryFilter.lastPlayed;
      case 'platform':
      default:
        return GameLibraryFilter.platform;
    }
  }

  Future<void> _updateSelectedFilter(GameLibraryFilter filter) async {
    if (_selectedFilter == filter) return;

    setState(() {
      _selectedFilter = filter;
    });
    await _settingsService.setDashboardLibraryFilter(
      _dashboardLibraryFilterToValue(filter),
    );
  }

  String _dashboardLayoutModeToValue(GameLayoutMode mode) {
    switch (mode) {
      case GameLayoutMode.list:
        return 'list';
      case GameLayoutMode.cards:
        return 'cards';
      case GameLayoutMode.carousel:
        return 'carousel';
    }
  }

  String _dashboardLibraryFilterToValue(GameLibraryFilter filter) {
    switch (filter) {
      case GameLibraryFilter.all:
        return 'all';
      case GameLibraryFilter.platform:
        return 'platform';
      case GameLibraryFilter.readyToPlay:
        return 'readyToPlay';
      case GameLibraryFilter.lastPlayed:
        return 'lastPlayed';
    }
  }

  List<Game> _filterGames(List<Game> games) {
    Iterable<Game> filtered = games;
    final query = _searchQuery.trim().toLowerCase();

    if (query.isNotEmpty) {
      filtered = filtered.where((game) {
        final name = game.name.toLowerCase();
        final description = (game.description ?? '').toLowerCase();
        return name.contains(query) || description.contains(query);
      });
    }

    return filtered.toList();
  }

  Widget _buildLibraryControls(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: 'Search games',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchDebounceTimer?.cancel();
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                              });
                            },
                            icon: const Icon(Icons.close),
                          )
                        : null,
                    filled: true,
                    fillColor: colorScheme.surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('All Games'),
                      showCheckmark: false,
                      selected: _selectedFilter == GameLibraryFilter.all,
                      onSelected: (_) =>
                          _updateSelectedFilter(GameLibraryFilter.all),
                    ),
                    ChoiceChip(
                      label: const Text('Platform'),
                      showCheckmark: false,
                      selected: _selectedFilter == GameLibraryFilter.platform,
                      onSelected: (_) =>
                          _updateSelectedFilter(GameLibraryFilter.platform),
                    ),
                    ChoiceChip(
                      label: const Text('Ready to Play'),
                      showCheckmark: false,
                      selected:
                          _selectedFilter == GameLibraryFilter.readyToPlay,
                      onSelected: (_) =>
                          _updateSelectedFilter(GameLibraryFilter.readyToPlay),
                    ),
                    ChoiceChip(
                      label: const Text('Last Played'),
                      showCheckmark: false,
                      selected: _selectedFilter == GameLibraryFilter.lastPlayed,
                      onSelected: (_) =>
                          _updateSelectedFilter(GameLibraryFilter.lastPlayed),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 8,
                children: [
                  Tooltip(
                    message: 'Cards view',
                    child: ChoiceChip(
                      label: const Icon(Icons.grid_view_rounded, size: 18),
                      showCheckmark: false,
                      selected:
                          _selectedLayoutMode == GameLayoutMode.cards ||
                          (_selectedFilter != GameLibraryFilter.platform &&
                              _selectedLayoutMode == GameLayoutMode.carousel),
                      onSelected: (_) =>
                          _updateLayoutMode(GameLayoutMode.cards),
                    ),
                  ),
                  Tooltip(
                    message: 'List view',
                    child: ChoiceChip(
                      label: const Icon(Icons.view_list_rounded, size: 18),
                      showCheckmark: false,
                      selected: _selectedLayoutMode == GameLayoutMode.list,
                      onSelected: (_) => _updateLayoutMode(GameLayoutMode.list),
                    ),
                  ),
                  if (_selectedFilter == GameLibraryFilter.platform)
                    Tooltip(
                      message: 'Carousel view',
                      child: ChoiceChip(
                        label: const Icon(
                          Icons.view_carousel_rounded,
                          size: 18,
                        ),
                        showCheckmark: false,
                        selected:
                            _selectedLayoutMode == GameLayoutMode.carousel,
                        onSelected: (_) =>
                            _updateLayoutMode(GameLayoutMode.carousel),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Game> _applySelectedFilter(List<Game> games) {
    switch (_selectedFilter) {
      case GameLibraryFilter.all:
      case GameLibraryFilter.platform:
        return List<Game>.from(games);
      case GameLibraryFilter.readyToPlay:
        return games.where(_isGameReadyToPlay).toList();
      case GameLibraryFilter.lastPlayed:
        final playedGames = games
            .where((game) => game.lastPlayed != null)
            .toList();
        playedGames.sort((a, b) => b.lastPlayed!.compareTo(a.lastPlayed!));
        return playedGames;
    }
  }

  bool _isGameReadyToPlay(Game game) {
    if (!game.isDownloadable) {
      return true;
    }
    final installPath = game.installPath;
    if (installPath == null || installPath.isEmpty) {
      return false;
    }
    return Directory(installPath).existsSync();
  }

  Widget _buildFlatGamesGrid(List<Game> games) {
    if (games.isEmpty) {
      final colorScheme = Theme.of(context).colorScheme;
      return Expanded(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.search_off,
                size: 56,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'No matching games',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Try a different search or filter.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    if (_selectedLayoutMode == GameLayoutMode.cards) {
      return Expanded(
        child: _AnimatedGameGrid(
          key: ValueKey('flat-grid-${_selectedFilter.name}'),
          games: games,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
            childAspectRatio: 0.667,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
          ),
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 16),
          itemBuilder: (context, game, animation) {
            return _buildAnimatedGameCard(context, game, animation);
          },
        ),
      );
    }

    return Expanded(
      child: _AnimatedFlatGameList(
        key: ValueKey('flat-list-${_selectedFilter.name}'),
        games: games,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        itemBuilder: _buildGameListTile,
        separatorHeight: 4,
      ),
    );
  }

  Widget _buildGamesBySource(List<Game> games) {
    if (games.isEmpty) {
      final colorScheme = Theme.of(context).colorScheme;
      return Expanded(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.search_off,
                size: 56,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'No matching games',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Try a different search.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    final groupedGames = <String, List<Game>>{};
    for (final game in games) {
      final group = _platformGroupLabel(game.platformType);
      groupedGames.putIfAbsent(group, () => <Game>[]).add(game);
    }

    const preferredOrder = <String>['Local', 'Steam', 'Epic', 'GOG'];
    final sortedGroups = groupedGames.entries.toList()
      ..sort((a, b) {
        final aIndex = preferredOrder.indexOf(a.key);
        final bIndex = preferredOrder.indexOf(b.key);
        final aRank = aIndex == -1 ? preferredOrder.length : aIndex;
        final bRank = bIndex == -1 ? preferredOrder.length : bIndex;
        if (aRank != bRank) {
          return aRank.compareTo(bRank);
        }
        return a.key.compareTo(b.key);
      });

    final sections = sortedGroups
        .map(
          (entry) => _PlatformSectionData(
            id: entry.key,
            title: entry.key,
            games: entry.value,
          ),
        )
        .toList();

    return Expanded(
      child: SingleChildScrollView(
        key: const ValueKey('source-list-platform'),
        padding: EdgeInsets.fromLTRB(
          _selectedLayoutMode == GameLayoutMode.cards ? 0 : 16,
          8,
          _selectedLayoutMode == GameLayoutMode.cards ? 0 : 16,
          16,
        ),
        child: _AnimatedPlatformSectionList(
          sections: sections,
          sectionBuilder: _buildGamesSection,
        ),
      ),
    );
  }

  String _platformGroupLabel(String? rawType) {
    final normalized = rawType?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty ||
        normalized == 'local' ||
        normalized == 'custom' ||
        normalized == 'archive' ||
        normalized == 'standalone') {
      return 'Downloadable';
    }

    if (normalized == 'steam') {
      return 'Steam';
    }

    if (normalized == 'epic') {
      return 'Epic';
    }

    if (normalized == 'gog') {
      return 'GOG';
    }

    return normalized
        .split(RegExp(r'[_\s-]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
        .join(' ');
  }

  Widget _buildGamesSection(String title, List<Game> games) {
    final sectionId = title.toLowerCase();
    final isExpanded = _sectionExpandedState[sectionId] ?? true;

    return _CollapsiblePlatformSection(
      title: title,
      games: games,
      isExpanded: isExpanded,
      onExpandedChanged: (expanded) async {
        await _toggleSectionState(sectionId, expanded);
      },
      layoutMode: _selectedLayoutMode,
      itemBuilder: _buildAnimatedGameCard,
      listItemBuilder: _buildGameListTile,
    );
  }

  String _formatLastPlayed(DateTime? lastPlayed) {
    if (lastPlayed == null) return 'Never played';
    final diff = DateTime.now().difference(lastPlayed);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }

  Widget _buildIconImage(String imagePath, {String? cachedPath}) {
    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      return CachedNetworkImage(
        networkUrl: imagePath,
        cachedPath: cachedPath,
        fit: BoxFit.cover,
        placeholder: const Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        errorWidget: const Icon(Icons.broken_image_rounded),
      );
    }

    if (imagePath.startsWith('assets/')) {
      return Image.asset(imagePath, fit: BoxFit.cover);
    }

    return Image.file(File(imagePath), fit: BoxFit.cover);
  }

  Widget _buildGameListLeading(BuildContext context, Game game) {
    final colorScheme = Theme.of(context).colorScheme;
    final iconPath = game.cachedIconPath ?? game.icon;

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 30,
        height: 30,
        color: colorScheme.surfaceContainerHigh,
        alignment: Alignment.center,
        child: (iconPath != null && iconPath.isNotEmpty)
            ? _buildIconImage(iconPath, cachedPath: game.cachedIconPath)
            : Icon(
                Icons.sports_esports_rounded,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
      ),
    );
  }

  Widget _buildGameListTile(BuildContext context, Game game) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final gameBloc = context.read<GameBloc>();
    final isRunning =
        gameBloc.launcherService?.sessionTracker?.isTracking(game.id) ?? false;
    final isLaunching = _launchingGames.contains(game.id);
    final isStopping = _stoppingGames.contains(game.id);
    final isReady = _isGameReadyToPlay(game);

    if (isRunning && isLaunching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _launchingGames.remove(game.id);
        });
      });
    }

    final playersText = game.playersOnline.isEmpty
        ? 'offline'
        : '${game.playersOnline.length} online';
    final subtitle =
        '${_platformGroupLabel(game.type)} • $playersText • ${_formatLastPlayed(game.lastPlayed)}';

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => context.push('/game/${game.id}', extra: game),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              _buildGameListLeading(context, game),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${game.name} • $subtitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              if (isReady)
                IconButton.filledTonal(
                  tooltip: isStopping
                      ? 'Stopping game'
                      : isRunning
                      ? 'Stop game'
                      : 'Play game',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(28, 28),
                    maximumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: isLaunching || isStopping
                      ? null
                      : () {
                          if (isRunning) {
                            _onStopGame(context, game);
                          } else {
                            _onLaunchGame(context, game);
                          }
                        },
                  icon: isLaunching || isStopping
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        )
                      : Icon(
                          isRunning
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _updateCurrentGames(List<Game> newGames) {
    if (!mounted) return;
    _games = List<Game>.from(newGames);
  }

  Widget _buildContentFromGames(List<Game> games) {
    final filteredGames = _applySelectedFilter(games);

    return Column(
      children: [
        _buildLibraryControls(context),
        if (_selectedFilter == GameLibraryFilter.platform)
          _buildGamesBySource(filteredGames)
        else
          _buildFlatGamesGrid(filteredGames),
      ],
    );
  }

  void _onLaunchGame(BuildContext context, Game game) {
    // Prevent launching if already in progress
    if (_launchingGames.contains(game.id)) return;

    setState(() {
      _launchingGames.add(game.id);
    });

    // If the play script calls getOrStartServer(), register the booting dialog
    // before dispatching so the launcher can show it when the handler fires.
    if (game.playScript?.contains('getOrStartServer') == true) {
      final launcher = context.read<GameBloc>().launcherService;
      launcher?.setBootingDialogCallback((future, gameName) {
        if (!mounted) return Future.value(null);
        return ServerBootingDialog.show(
          context,
          serverFuture: future,
          gameName: gameName,
        );
      });
    }

    // Show launching message
    context.showBanner(
      'Launching ${game.name}…',
      autoDismiss: const Duration(seconds: 2),
    );

    // Dispatch launch event
    context.read<GameBloc>().add(LaunchGame(game.id));

    // Clear launching state after 3 seconds
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _launchingGames.remove(game.id);
        });
      }
    });
  }

  Future<void> _onStopGame(BuildContext context, Game game) async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Theme.of(dialogContext).colorScheme.error,
            ),
            const SizedBox(width: 16),
            const Text('Stop Game?'),
          ],
        ),
        content: Text(
          'Are you sure you want to stop ${game.name}?\n\nAny unsaved progress may be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Stop Game'),
          ),
        ],
      ),
    );

    // Only stop if user confirmed
    if (confirmed == true && context.mounted) {
      if (_stoppingGames.contains(game.id)) return;
      setState(() => _stoppingGames.add(game.id));

      // Show stopping message
      context.showBanner(
        'Stopping ${game.name}…',
        autoDismiss: const Duration(seconds: 2),
      );

      // Dispatch stop event
      try {
        await context
            .read<GameBloc>()
            .launcherService
            ?.sessionTracker
            ?.stopTrackingGame(game.id, killProcess: true);
      } finally {
        if (mounted) setState(() => _stoppingGames.remove(game.id));
      }
    }
  }

  Widget _buildAnimatedGameCard(
    BuildContext context,
    Game game,
    Animation<double> animation, {
    Key? key,
  }) {
    final gameBloc = context.read<GameBloc>();
    final isRunning =
        gameBloc.launcherService?.sessionTracker?.isTracking(game.id) ?? false;
    final isLaunching = _launchingGames.contains(game.id);
    final isStopping = _stoppingGames.contains(game.id);

    // Clear launching state if game is now running
    if (isRunning && isLaunching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _launchingGames.remove(game.id);
          });
        }
      });
    }

    return ScaleTransition(
      key: key,
      scale: CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInBack,
      ),
      child: FadeTransition(
        opacity: animation,
        child: GameCard(
          game: game,
          onTap: () => context.push('/game/${game.id}', extra: game),
          onPlay: () => _onLaunchGame(context, game),
          onStop: () => _onStopGame(context, game),
          isRunning: isRunning,
          isLaunching: isLaunching,
          isStopping: isStopping,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocListener<GameBloc, GameState>(
      listenWhen: (previous, current) {
        // Always listen to GameError states, even if previous was also GameError
        // This ensures snackbar shows every time a launch fails
        return current is GameError &&
            current.message.contains('Failed to launch');
      },
      listener: (context, state) {
        // Show error snackbar when game launch fails
        if (state is GameError && state.message.contains('Failed to launch')) {
          context.showBanner(
            state.message,
            actionLabel: 'Dismiss',
            onAction: () {},
            type: AppNotificationType.error,
          );
        }
      },
      child: BlocBuilder<GameBloc, GameState>(
        builder: (context, state) {
          if (state is GameLoading) {
            return Container(
              color: Theme.of(context).colorScheme.surface,
              child: const Center(child: CircularProgressIndicator()),
            );
          } else if (state is GameError) {
            // Don't show full-screen error for launch failures (already shown in snackbar)
            if (state.message.contains('Failed to launch')) {
              // Keep showing the current games - don't reload the entire page
              if (_games.isNotEmpty) {
                return _buildContentFromGames(_games);
              }
              return const SizedBox.shrink();
            }

            // Show full-screen error for other types of errors (like loading failures)
            return Container(
              color: Theme.of(context).colorScheme.surface,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 64,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Error: ${state.message}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => context.read<GameBloc>().add(
                        LoadGames(context: context),
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          } else if (state is GameLoaded) {
            if (state.games.isEmpty) {
              return Container(
                color: Theme.of(context).colorScheme.surface,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.sports_esports_outlined,
                        size: 64,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 16),
                      if (state.hiddenGamesCount > 0) ...[
                        Text(
                          '${state.hiddenGamesCount} ${state.hiddenGamesCount == 1 ? 'game is' : 'games are'} hidden',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Only installed games are shown.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => context.read<GameBloc>().add(
                            ShowAllGames(context: context),
                          ),
                          icon: const Icon(Icons.visibility),
                          label: const Text('Show all games'),
                        ),
                      ] else ...[
                        Text(
                          'No games found',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Add some games to get started',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }

            final visibleGames = _filterGames(state.games);

            // Keep cached view data for launch-failure fallback state.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _updateCurrentGames(visibleGames);
            });

            return Container(
              color: Theme.of(context).colorScheme.surface,
              child: _buildContentFromGames(visibleGames),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }
}

class _CollapsiblePlatformSection extends StatefulWidget {
  final String title;
  final List<Game> games;
  final bool isExpanded;
  final Future<void> Function(bool expanded)? onExpandedChanged;
  final GameLayoutMode layoutMode;
  final Widget Function(
    BuildContext context,
    Game game,
    Animation<double> animation,
  )
  itemBuilder;
  final Widget Function(BuildContext context, Game game) listItemBuilder;

  const _CollapsiblePlatformSection({
    required this.title,
    required this.games,
    required this.isExpanded,
    this.onExpandedChanged,
    required this.layoutMode,
    required this.itemBuilder,
    required this.listItemBuilder,
  });

  @override
  State<_CollapsiblePlatformSection> createState() =>
      _CollapsiblePlatformSectionState();
}

class _CollapsiblePlatformSectionState
    extends State<_CollapsiblePlatformSection> {
  late bool _isExpanded;
  final CarouselController _carouselController = CarouselController();

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.isExpanded;
  }

  @override
  void didUpdateWidget(covariant _CollapsiblePlatformSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isExpanded != widget.isExpanded) {
      _isExpanded = widget.isExpanded;
    }
  }

  @override
  void dispose() {
    _carouselController.dispose();
    super.dispose();
  }

  void _handleCarouselPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0 ||
        !_carouselController.hasClients) {
      return;
    }

    final position = _carouselController.position;
    final delta = axisDirectionIsReversed(position.axisDirection)
        ? -event.scrollDelta.dy
        : event.scrollDelta.dy;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      position.pointerScroll(delta);
      (event as PointerScrollEvent).respond(allowPlatformDefault: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.layoutMode == GameLayoutMode.cards ? 16 : 0,
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: _isExpanded
                    ? 'Collapse ${widget.title}'
                    : 'Expand ${widget.title}',
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(
                  minimumSize: const Size(28, 28),
                  maximumSize: const Size(28, 28),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () async {
                  final nextExpanded = !_isExpanded;
                  setState(() {
                    _isExpanded = nextExpanded;
                  });
                  await widget.onExpandedChanged?.call(nextExpanded);
                },
                icon: Icon(
                  _isExpanded ? Icons.remove_rounded : Icons.add_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.title,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_isExpanded) ...[
          const SizedBox(height: 12),
          AnimatedSize(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            clipBehavior: Clip.none,
            child: _buildSectionContent(context),
          ),
        ],
      ],
    );
  }

  Widget _buildSectionContent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    if (widget.games.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          'No games in this category',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    if (widget.layoutMode == GameLayoutMode.carousel) {
      return ScrollConfiguration(
        behavior: const MaterialScrollBehavior().copyWith(
          dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.trackpad},
          scrollbars: false,
        ),
        child: Listener(
          onPointerSignal: _handleCarouselPointerSignal,
          child: SizedBox(
            height: 334,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const cardWidth = 180.0;
                const spacing = 16.0;
                final fullCardCount = math.max(
                  1,
                  (constraints.maxWidth / (cardWidth + spacing) - 2 / 3)
                      .round(),
                );

                return Scrollbar(
                  controller: _carouselController,
                  thumbVisibility: true,
                  child: CarouselView.weightedBuilder(
                    key: ValueKey('group-carousel-${widget.title}'),
                    controller: _carouselController,
                    flexWeights: [1, ...List.filled(fullCardCount, 3), 1],
                    itemCount: widget.games.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: spacing / 2,
                        vertical: 32,
                      ),
                      child: widget.itemBuilder(
                        context,
                        widget.games[index],
                        const AlwaysStoppedAnimation<double>(1),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    if (widget.layoutMode == GameLayoutMode.list) {
      return _AnimatedGameList(
        key: ValueKey('group-list-${widget.title}'),
        games: widget.games,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        shrinkWrap: true,
        itemBuilder: widget.listItemBuilder,
        separatorHeight: 4,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const maxCrossAxisExtent = 180.0;
        const spacing = 16.0;
        const hoverPadding = 32.0;
        const childAspectRatio = 0.667;

        final contentWidth = math.max(
          0.0,
          constraints.maxWidth - hoverPadding * 2,
        );
        final columns = math.max(
          1,
          (contentWidth / (maxCrossAxisExtent + spacing)).ceil(),
        );
        final tileWidth = (contentWidth - (columns - 1) * spacing) / columns;
        final tileHeight = tileWidth / childAspectRatio;
        final rows = (widget.games.length / columns).ceil();
        final gridHeight = rows * tileHeight + math.max(0, rows - 1) * spacing;

        return SizedBox(
          height: gridHeight,
          child: _AnimatedGameGrid(
            key: ValueKey('group-grid-${widget.title}'),
            games: widget.games,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: maxCrossAxisExtent,
              childAspectRatio: childAspectRatio,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
            ),
            padding: const EdgeInsets.symmetric(horizontal: hoverPadding),
            physics: const NeverScrollableScrollPhysics(),
            itemBuilder: (context, game, animation) {
              return widget.itemBuilder(context, game, animation);
            },
          ),
        );
      },
    );
  }
}
