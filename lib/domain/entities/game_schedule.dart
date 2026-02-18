class GameSchedule {
  final int id;
  final int gameId;
  final int userId;
  final DateTime scheduledAt;
  final DateTime? endAt;
  final String title;
  final String? description;
  final String displayTitle;
  final bool isRecurring;
  final String? recurrencePattern;
  final int? recurrenceInterval;
  final DateTime? recurrenceEndDate;
  final bool isActive;
  final bool isCurrentlyScheduled;
  final bool isPast;
  final int durationMinutes;
  final GameScheduleGame? game;
  final GameScheduleUser? user;
  final DateTime createdAt;
  final DateTime updatedAt;

  const GameSchedule({
    required this.id,
    required this.gameId,
    required this.userId,
    required this.scheduledAt,
    this.endAt,
    required this.title,
    this.description,
    required this.displayTitle,
    required this.isRecurring,
    this.recurrencePattern,
    this.recurrenceInterval,
    this.recurrenceEndDate,
    required this.isActive,
    required this.isCurrentlyScheduled,
    required this.isPast,
    required this.durationMinutes,
    this.game,
    this.user,
    required this.createdAt,
    required this.updatedAt,
  });

  factory GameSchedule.fromJson(Map<String, dynamic> json) {
    return GameSchedule(
      id: json['id'] as int,
      gameId: json['game_id'] as int,
      userId: json['user_id'] as int,
      scheduledAt: DateTime.parse(json['scheduled_at'] as String),
      endAt: json['end_at'] != null && json['end_at'] != '' ? DateTime.parse(json['end_at'] as String) : null,
      title: json['title'] as String? ?? '',
      description: json['description'] as String?,
      displayTitle: json['display_title'] as String? ?? json['title'] as String? ?? '',
      isRecurring: json['is_recurring'] as bool? ?? false,
      recurrencePattern: json['recurrence_pattern'] as String?,
      recurrenceInterval: json['recurrence_interval'] as int?,
      recurrenceEndDate: json['recurrence_end_date'] != null && json['recurrence_end_date'] != ''
          ? DateTime.parse(json['recurrence_end_date'] as String)
          : null,
      isActive: json['is_active'] as bool? ?? true,
      isCurrentlyScheduled: json['is_currently_scheduled'] as bool? ?? false,
      isPast: json['is_past'] as bool? ?? false,
      durationMinutes: json['duration_minutes'] as int? ?? 0,
      game: json['game'] != null ? GameScheduleGame.fromJson(json['game'] as Map<String, dynamic>) : null,
      user: json['user'] != null ? GameScheduleUser.fromJson(json['user'] as Map<String, dynamic>) : null,
      createdAt: json['created_at'] != null && json['created_at'] != ''
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
      updatedAt: json['updated_at'] != null && json['updated_at'] != ''
          ? DateTime.parse(json['updated_at'] as String)
          : DateTime.now(),
    );
  }

  DateTime get effectiveEndAt => endAt ?? scheduledAt.add(Duration(minutes: durationMinutes));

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

class GameScheduleGame {
  final int id;
  final String gameId;
  final String name;
  final String? description;
  final String? icon;
  final String? logo;
  final String? headerImage;
  final String? imageCard;
  final String? heroImage;
  final String? archives;
  final String? type;
  final String? install;
  final String? uninstall;
  final String? play;
  final int needsKey;
  final String? executable;
  final List<dynamic>? executables;
  final String? status;
  final DateTime createdAt;
  final DateTime updatedAt;

  const GameScheduleGame({
    required this.id,
    required this.gameId,
    required this.name,
    this.description,
    this.icon,
    this.logo,
    this.headerImage,
    this.imageCard,
    this.heroImage,
    this.archives,
    this.type,
    this.install,
    this.uninstall,
    this.play,
    required this.needsKey,
    this.executable,
    this.executables,
    this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  factory GameScheduleGame.fromJson(Map<String, dynamic> json) {
    return GameScheduleGame(
      id: json['id'] as int,
      gameId: json['game_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String?,
      icon: json['icon'] as String?,
      logo: json['logo'] as String?,
      headerImage: json['headerImage'] as String?,
      imageCard: json['imageCard'] as String?,
      heroImage: json['heroImage'] as String?,
      archives: json['archives'] as String?,
      type: json['type'] as String?,
      install: json['install'] as String?,
      uninstall: json['uninstall'] as String?,
      play: json['play'] as String?,
      needsKey: json['needs_key'] as int? ?? 0,
      executable: json['executable'] as String?,
      executables: json['executables'] as List<dynamic>?,
      status: json['status'] as String?,
      createdAt: json['created_at'] != null && json['created_at'] != ''
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
      updatedAt: json['updated_at'] != null && json['updated_at'] != ''
          ? DateTime.parse(json['updated_at'] as String)
          : DateTime.now(),
    );
  }
}

class GameScheduleUser {
  final int id;
  final String name;

  const GameScheduleUser({required this.id, required this.name});

  factory GameScheduleUser.fromJson(Map<String, dynamic> json) {
    return GameScheduleUser(id: json['id'] as int, name: json['name'] as String? ?? 'Unknown');
  }
}

class GameSchedulesResponse {
  final List<GameSchedule> data;
  final PaginationLinks links;
  final PaginationMeta meta;

  const GameSchedulesResponse({required this.data, required this.links, required this.meta});

  factory GameSchedulesResponse.fromJson(Map<String, dynamic> json) {
    return GameSchedulesResponse(
      data: (json['data'] as List).map((e) => GameSchedule.fromJson(e as Map<String, dynamic>)).toList(),
      links: PaginationLinks.fromJson(json['links'] as Map<String, dynamic>),
      meta: PaginationMeta.fromJson(json['meta'] as Map<String, dynamic>),
    );
  }
}

class PaginationLinks {
  final String? first;
  final String? last;
  final String? prev;
  final String? next;

  const PaginationLinks({this.first, this.last, this.prev, this.next});

  factory PaginationLinks.fromJson(Map<String, dynamic> json) {
    return PaginationLinks(
      first: json['first'] as String?,
      last: json['last'] as String?,
      prev: json['prev'] as String?,
      next: json['next'] as String?,
    );
  }
}

class PaginationMeta {
  final int currentPage;
  final int? from;
  final int lastPage;
  final List<PaginationLink> links;
  final String path;
  final int perPage;
  final int? to;
  final int total;

  const PaginationMeta({
    required this.currentPage,
    required this.from,
    required this.lastPage,
    required this.links,
    required this.path,
    required this.perPage,
    required this.to,
    required this.total,
  });

  factory PaginationMeta.fromJson(Map<String, dynamic> json) {
    return PaginationMeta(
      currentPage: json['current_page'] as int,
      from: json['from'] as int?,
      lastPage: json['last_page'] as int,
      links: (json['links'] as List).map((e) => PaginationLink.fromJson(e as Map<String, dynamic>)).toList(),
      path: json['path'] as String,
      perPage: json['per_page'] as int,
      to: json['to'] as int?,
      total: json['total'] as int,
    );
  }
}

class PaginationLink {
  final String? url;
  final String label;
  final int? page;
  final bool active;

  const PaginationLink({this.url, required this.label, this.page, required this.active});

  factory PaginationLink.fromJson(Map<String, dynamic> json) {
    return PaginationLink(
      url: json['url'] as String?,
      label: json['label'] as String,
      page: json['page'] as int?,
      active: json['active'] as bool,
    );
  }
}
