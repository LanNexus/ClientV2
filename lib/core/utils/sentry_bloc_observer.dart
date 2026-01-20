import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// BLoC observer that reports errors and events to Sentry
class SentryBlocObserver extends BlocObserver {
  @override
  void onCreate(BlocBase bloc) {
    super.onCreate(bloc);
    Sentry.addBreadcrumb(
      Breadcrumb(message: 'BLoC created: ${bloc.runtimeType}', category: 'bloc', level: SentryLevel.info),
    );
  }

  @override
  void onEvent(Bloc bloc, Object? event) {
    super.onEvent(bloc, event);
    Sentry.addBreadcrumb(
      Breadcrumb(
        message: 'BLoC event: ${bloc.runtimeType} - ${event.runtimeType}',
        category: 'bloc.event',
        level: SentryLevel.info,
        data: {'bloc': bloc.runtimeType.toString(), 'event': event.runtimeType.toString()},
      ),
    );
  }

  @override
  void onChange(BlocBase bloc, Change change) {
    super.onChange(bloc, change);
    // Only log state changes in debug mode to avoid noise
    // Sentry.addBreadcrumb(
    //   Breadcrumb(
    //     message: 'BLoC state change: ${bloc.runtimeType}',
    //     category: 'bloc.change',
    //     level: SentryLevel.debug,
    //   ),
    // );
  }

  @override
  void onError(BlocBase bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    // Report BLoC errors to Sentry with context
    Sentry.captureException(
      error,
      stackTrace: stackTrace,
      hint: Hint.withMap({'bloc': bloc.runtimeType.toString(), 'bloc_state': bloc.state.runtimeType.toString()}),
    );
  }

  @override
  void onClose(BlocBase bloc) {
    super.onClose(bloc);
    Sentry.addBreadcrumb(
      Breadcrumb(message: 'BLoC closed: ${bloc.runtimeType}', category: 'bloc', level: SentryLevel.info),
    );
  }
}
