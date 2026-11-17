import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/domain/entities/game_schedule.dart';
import 'package:lannexus/presentation/widgets/schedule_calendar_view.dart';
import 'package:lannexus/presentation/widgets/schedule_countdown_widget.dart';
import 'package:lannexus/presentation/widgets/schedule_list_view.dart';

GameSchedule _event({Duration startsIn = const Duration(minutes: -30)}) {
  final now = DateTime.now();
  final start = now.add(startsIn);
  return GameSchedule(
    id: 'event',
    name: 'Community game night',
    description: 'Join the community for a game.',
    scheduledAt: start,
    endAt: start.add(const Duration(hours: 2)),
    activityCount: 2,
    createdAt: now,
    updatedAt: now,
  );
}

double _contrast(Color foreground, Color background) {
  final first = foreground.computeLuminance();
  final second = background.computeLuminance();
  return first > second ? (first + 0.05) / (second + 0.05) : (second + 0.05) / (first + 0.05);
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 360,
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness),
      ),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 1000), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final width in [320.0, 360.0, 1000.0]) {
    testWidgets('live timers wrap only when needed at $width pixels', (tester) async {
      await _pump(
        tester,
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ScheduleCountdownWidget(schedules: [_event()]),
        ),
        width: width,
      );

      final elapsed = tester.getTopLeft(find.text('Elapsed'));
      final remaining = tester.getTopLeft(find.text('Remaining'));
      if (width < 500) {
        expect(remaining.dy, greaterThan(elapsed.dy));
      } else {
        expect(remaining.dy, closeTo(elapsed.dy, 0.01));
        expect(remaining.dx, greaterThan(elapsed.dx));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('upcoming timer fits a narrow screen with larger text', (tester) async {
    await _pump(
      tester,
      SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ScheduleCountdownWidget(schedules: [_event(startsIn: const Duration(days: 2))]),
      ),
      width: 320,
      textScale: 1.5,
    );
    expect(find.text('NEXT EVENT'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final brightness in Brightness.values) {
    for (final calendar in [false, true]) {
      testWidgets('${brightness.name} ${calendar ? 'calendar' : 'list'} live cards are subdued and readable', (
        tester,
      ) async {
        final schedules = [_event()];
        await _pump(
          tester,
          calendar
              ? ScheduleCalendarView(schedules: schedules)
              : CustomScrollView(slivers: [ScheduleListView(schedules: schedules)]),
          width: 320,
          brightness: brightness,
          textScale: 1.3,
        );

        final card = tester.widget<Card>(find.byType(Card).last);
        final scheme = Theme.of(tester.element(find.byType(Card).last)).colorScheme;
        expect(card.color, scheme.surfaceContainerLow);
        final title = tester.widget<Text>(find.text('Community game night'));
        expect(_contrast(title.style!.color!, card.color!), greaterThanOrEqualTo(4.5));

        final live = tester.widget<Text>(find.text('LIVE'));
        final badge = tester.widget<Container>(
          find.ancestor(of: find.text('LIVE'), matching: find.byType(Container)).first,
        );
        final badgeColor = (badge.decoration! as BoxDecoration).color!;
        expect(_contrast(live.style!.color!, badgeColor), greaterThanOrEqualTo(4.5));
        final details = tester.widget<Text>(find.text('120 min'));
        expect(_contrast(details.style!.color!, card.color!), greaterThanOrEqualTo(4.5));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('empty event list uses Events wording', (tester) async {
    await _pump(tester, const CustomScrollView(slivers: [ScheduleListView(schedules: [])]));
    expect(find.text('No events found'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
