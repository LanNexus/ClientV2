class GameSchedule {
  final String id;
  final DateTime scheduledAt;
  final DateTime endAt;
  final String name;
  final String? description;
  final int activityCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  const GameSchedule({
    required this.id,
    required this.scheduledAt,
    required this.endAt,
    required this.name,
    this.description,
    required this.activityCount,
    required this.createdAt,
    required this.updatedAt,
  });

  factory GameSchedule.fromEventJson(Map<String, dynamic> json) {
    return GameSchedule(
      id: json['id'] as String,
      scheduledAt: DateTime.parse(json['startDate'] as String),
      endAt: DateTime.parse(json['endDate'] as String),
      name: json['name'] as String,
      description: json['description'] as String?,
      activityCount: (json['activityCount'] as num).toInt(),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  String get displayTitle => name;
  DateTime get effectiveEndAt => endAt;
  int get durationMinutes => endAt.difference(scheduledAt).inMinutes;
  bool get isPast => endAt.isBefore(DateTime.now());

  bool isHappeningNow() {
    final now = DateTime.now();
    return now.isAfter(scheduledAt) && now.isBefore(effectiveEndAt);
  }

  Duration? getTimeUntilStart() {
    final now = DateTime.now();
    if (now.isBefore(scheduledAt)) {
      return scheduledAt.difference(now);
    }
    return null;
  }

  Duration? getTimeElapsed() {
    if (isHappeningNow()) {
      return DateTime.now().difference(scheduledAt);
    }
    return null;
  }

  Duration? getTimeRemaining() {
    if (isHappeningNow()) {
      return effectiveEndAt.difference(DateTime.now());
    }
    return null;
  }
}

class GameSchedulesResponse {
  final List<GameSchedule> data;
  final PaginationLinks links;
  final PaginationMeta meta;

  const GameSchedulesResponse({required this.data, required this.links, required this.meta});

  factory GameSchedulesResponse.fromJson(Map<String, dynamic> json) {
    final meta = json['meta'] as Map<String, dynamic>;
    return GameSchedulesResponse(
      data: (json['items'] as List).map((e) => GameSchedule.fromEventJson(e as Map<String, dynamic>)).toList(),
      links: const PaginationLinks(),
      meta: PaginationMeta(
        currentPage: meta['page'] as int,
        lastPage: meta['totalPages'] as int,
        perPage: meta['perPage'] as int,
        total: meta['total'] as int,
      ),
    );
  }
}

class PaginationLinks {
  final String? first;
  final String? last;
  final String? prev;
  final String? next;

  const PaginationLinks({this.first, this.last, this.prev, this.next});
}

class PaginationMeta {
  final int currentPage;
  final int lastPage;
  final int perPage;
  final int total;

  const PaginationMeta({
    required this.currentPage,
    required this.lastPage,
    required this.perPage,
    required this.total,
  });
}
