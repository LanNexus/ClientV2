import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/game.dart';

class GameLaunchPopup extends ValueNotifier<Game?> {
  GameLaunchPopup._() : super(null);
  static final GameLaunchPopup instance = GameLaunchPopup._();

  Object? _owner;
  Completer<bool>? _pending;

  void attach(Object owner) {
    if (_owner != owner) cancel();
    _owner = owner;
  }

  void detach(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    cancel();
  }

  Future<bool> show(Game game) {
    if (_owner == null || _pending != null) return Future.value(false);
    final pending = Completer<bool>();
    _pending = pending;
    value = game;
    return pending.future;
  }

  void launch() => _finish(true);
  void cancel() => _finish(false);

  void _finish(bool launch) {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    value = null;
    pending.complete(launch);
  }
}
