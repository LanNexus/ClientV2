import 'package:equatable/equatable.dart';

abstract class GameScheduleEvent extends Equatable {
  const GameScheduleEvent();

  @override
  List<Object?> get props => [];
}

class LoadGameSchedules extends GameScheduleEvent {
  final int page;
  final int perPage;

  const LoadGameSchedules({this.page = 1, this.perPage = 50});

  @override
  List<Object?> get props => [page, perPage];
}

class RefreshGameSchedules extends GameScheduleEvent {
  const RefreshGameSchedules();
}

class LoadMoreGameSchedules extends GameScheduleEvent {
  const LoadMoreGameSchedules();
}
