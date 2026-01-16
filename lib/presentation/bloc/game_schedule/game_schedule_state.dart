import 'package:equatable/equatable.dart';
import '../../../domain/entities/game_schedule.dart';

abstract class GameScheduleState extends Equatable {
  const GameScheduleState();

  @override
  List<Object?> get props => [];
}

class GameScheduleInitial extends GameScheduleState {
  const GameScheduleInitial();
}

class GameScheduleLoading extends GameScheduleState {
  const GameScheduleLoading();
}

class GameScheduleLoaded extends GameScheduleState {
  final List<GameSchedule> schedules;
  final PaginationMeta meta;
  final PaginationLinks links;
  final bool isLoadingMore;

  const GameScheduleLoaded({
    required this.schedules,
    required this.meta,
    required this.links,
    this.isLoadingMore = false,
  });

  @override
  List<Object?> get props => [schedules, meta, links, isLoadingMore];

  GameScheduleLoaded copyWith({
    List<GameSchedule>? schedules,
    PaginationMeta? meta,
    PaginationLinks? links,
    bool? isLoadingMore,
  }) {
    return GameScheduleLoaded(
      schedules: schedules ?? this.schedules,
      meta: meta ?? this.meta,
      links: links ?? this.links,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

class GameScheduleError extends GameScheduleState {
  final String message;

  const GameScheduleError(this.message);

  @override
  List<Object?> get props => [message];
}
