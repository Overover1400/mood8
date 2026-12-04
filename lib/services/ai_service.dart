import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/chat_message.dart';
import 'auth_service.dart';
import 'preferences_service.dart';
import '../models/daily_data.dart';
import '../models/routine_category.dart';

/// What kind of 402 the backend returned. Determines which UI the
/// client should surface — a paywall for the tiers that can convert
/// out of the limit, a friendly "resets" dialog for premium users
/// who've hit a cap they can't buy out of.
enum AiLimitKind {
  /// Not a limit — a genuine error condition.
  none,
  /// Free-tier daily *message* cap on /api/chat or /api/coach/chat
  /// (the existing 5-msg/day rate limit tracked in ChatUsage).
  dailyMessageFree,
  /// Free user hit their per-day gpt-4o allowance (Coach + habit
  /// generation combined). Client → paywall with upgrade nudge.
  gpt4oFreeDaily,
  /// Premium user hit their per-day gpt-4o allowance. Client →
  /// "resets tomorrow" dialog. No paywall — they already pay.
  gpt4oPremiumDaily,
  /// User (either tier) hit the per-month gpt-4o backstop. Client →
  /// "resets next month" dialog.
  gpt4oMonthly,
}

class AiException implements Exception {
  AiException(
    this.message, {
    this.retryable = true,
    this.dailyLimitReached = false,
    this.limitKind = AiLimitKind.none,
  });
  final String message;
  final bool retryable;
  /// Backend returned 402 that should push the paywall — kept as a
  /// simple boolean for backward compat with call sites that don't
  /// need to distinguish message-limit from gpt-4o-limit. New code
  /// should read [limitKind] for the precise cause.
  final bool dailyLimitReached;
  /// The precise 402 kind. Callers switch on this to pick the right
  /// UI: paywall for [dailyMessageFree] + [gpt4oFreeDaily], soft
  /// dialog for [gpt4oPremiumDaily] + [gpt4oMonthly].
  final AiLimitKind limitKind;

  @override
  String toString() => 'AiException: $message';
}

class ReflectionResult {
  ReflectionResult({
    required this.reflection,
    this.suggestion,
    this.identityScores,
  });

  final String reflection;
  final String? suggestion;
  final Map<String, double>? identityScores;
}

class RoutineSuggestion {
  RoutineSuggestion({
    required this.title,
    required this.hour,
    required this.minute,
    required this.durationMinutes,
    required this.category,
    required this.meta,
  });

  final String title;
  final int hour;
  final int minute;
  final int durationMinutes;
  final RoutineCategory category;
  final String meta;
}

class AiService {
  AiService({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? 'https://mood8.app/api';

  final http.Client _client;
  final String _baseUrl;
  static const Duration _timeout = Duration(seconds: 30);

  Future<bool> healthCheck() async {
    try {
      final res = await _client
          .get(Uri.parse('$_baseUrl/health'))
          .timeout(_timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('AiService.healthCheck failed: $e');
      return false;
    }
  }

  Future<ReflectionResult> getReflection(DailyData data) async {
    final body = await _postJson('/reflect', data.toJson());
    final text = _pickString(body, const ['reflection', 'text', 'content']);
    if (text == null || text.isEmpty) {
      throw AiException('Empty reflection from server.', retryable: true);
    }
    return ReflectionResult(
      reflection: text,
      suggestion: _pickString(body, const ['suggestion', 'next_action']),
      identityScores: _readIdentityScores(body['identity_scores']),
    );
  }

  /// Coach chat — same payload shape as [chat] but routes to the
  /// habit-design endpoint and may include a structured
  /// [proposedHabits] block the UI renders as a "Add these habits?"
  /// card. Throws [AiException] with `dailyLimitReached: true` on
  /// the free-tier 402 so callers can pop the upgrade prompt.
  Future<CoachChatReply> coachChat(
    List<ChatMessage> messages, {
    DailyData? context,
  }) async {
    final payload = <String, dynamic>{
      'messages': messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
      if (context != null) 'context': context.toJson(),
    };
    final body = await _postJson('/coach/chat', payload);
    return CoachChatReply.fromJson(body);
  }

  Future<String> chat(
    List<ChatMessage> messages, {
    DailyData? context,
  }) async {
    final payload = <String, dynamic>{
      'messages': messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
      if (context != null) 'context': context.toJson(),
    };
    final body = await _postJson('/chat', payload);
    final text = _pickString(
        body, const ['message', 'response', 'reply', 'content']);
    if (text == null || text.isEmpty) {
      throw AiException('Empty reply from server.', retryable: true);
    }
    return text;
  }

  Future<String> explainInsight({
    required String title,
    String? description,
  }) async {
    final body = await _postJson('/chat', {
      'messages': [
        {
          'role': 'system',
          'content':
              'You are Mood8 coach. Given a discovered personal pattern, '
                  'explain in 2 short, warm sentences why it likely matters '
                  'and one concrete next action. No emoji, no preamble.',
        },
        {
          'role': 'user',
          'content': description == null ? title : '$title\n\n$description',
        },
      ],
    });
    return _pickString(
            body, const ['message', 'response', 'reply', 'content']) ??
        '';
  }

  Future<String> weeklyNarrative({
    required String summary,
    DailyData? context,
  }) async {
    final body = await _postJson('/chat', {
      'messages': [
        {
          'role': 'system',
          'content':
              'You are Mood8 coach. Write 3-5 sentences of an honest, '
                  'warm narrative about the user\'s week using only the '
                  'facts provided. No bullet points, no emoji.',
        },
        {'role': 'user', 'content': summary},
      ],
      if (context != null) 'context': context.toJson(),
    });
    return _pickString(
            body, const ['message', 'response', 'reply', 'content']) ??
        '';
  }

  Future<RoutineSuggestion?> getSuggestion(DailyData data) async {
    final body = await _postJson('/suggest', data.toJson());
    final suggestion = body['suggestion'] is Map<String, dynamic>
        ? body['suggestion'] as Map<String, dynamic>
        : body;
    final title = _pickString(suggestion, const ['title', 'name']);
    if (title == null || title.isEmpty) return null;

    final timeStr = _pickString(suggestion, const ['time']);
    int hour = 9;
    int minute = 0;
    if (timeStr != null && timeStr.contains(':')) {
      final parts = timeStr.split(':');
      hour = int.tryParse(parts[0]) ?? hour;
      minute = int.tryParse(parts[1]) ?? minute;
    } else {
      hour = (suggestion['hour'] as num?)?.toInt() ?? hour;
      minute = (suggestion['minute'] as num?)?.toInt() ?? minute;
    }

    final duration = (suggestion['duration_minutes'] as num?)?.toInt() ??
        (suggestion['duration'] as num?)?.toInt() ??
        30;
    final catRaw = _pickString(suggestion, const ['category']) ?? 'work';
    final category = RoutineCategory.values.firstWhere(
      (c) => c.name == catRaw.toLowerCase(),
      orElse: () => RoutineCategory.work,
    );

    return RoutineSuggestion(
      title: title,
      hour: hour,
      minute: minute,
      durationMinutes: duration,
      category: category,
      meta: _pickString(suggestion, const ['meta', 'note', 'description']) ??
          '',
    );
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'content-type': 'application/json',
    };
    final token = AuthService().token;
    if (token != null) {
      headers['authorization'] = 'Bearer $token';
    }
    if (PreferencesService.instance.coachEuRegion) {
      headers['x-coach-region'] = 'eu';
    }
    http.Response res;
    try {
      res = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw AiException(
        'Mood8 is thinking deeply… try again in a moment.',
        retryable: true,
      );
    } catch (e) {
      throw AiException(
        "Can't reach Mood8 right now. Check your connection.",
        retryable: true,
      );
    }

    if (res.statusCode == 402) {
      // The server sends structured detail on 402. FastAPI wraps that
      // in {"detail": {...}} — parse both shapes.
      Map<String, dynamic> body = const {};
      Map<String, dynamic> detail = const {};
      try {
        final raw = jsonDecode(res.body);
        if (raw is Map<String, dynamic>) {
          body = raw;
          final d = raw['detail'];
          if (d is Map<String, dynamic>) detail = d;
        }
      } catch (_) {/* leave detail empty — falls to defaults */}
      final errorCode = (detail['error'] as String?) ??
          (body['error'] as String?) ??
          '';
      final serverMsg = (detail['message'] as String?) ??
          (body['message'] as String?);
      // Map the server's error code to the client's AiLimitKind so
      // callers pick the right UI (paywall vs "resets" dialog).
      AiLimitKind kind;
      String fallbackMsg;
      switch (errorCode) {
        case 'gpt4o_free_daily_limit':
          kind = AiLimitKind.gpt4oFreeDaily;
          fallbackMsg =
              "You've reached today's Coach limit — it resets "
              "tomorrow. Upgrade to Premium for more Coach access.";
          break;
        case 'gpt4o_premium_daily_limit':
          kind = AiLimitKind.gpt4oPremiumDaily;
          fallbackMsg =
              "You've reached today's Coach limit — it resets "
              "tomorrow.";
          break;
        case 'gpt4o_monthly_limit':
          kind = AiLimitKind.gpt4oMonthly;
          fallbackMsg = "You've reached this month's Coach limit.";
          break;
        default:
          // Legacy 402 = free-tier daily message rate limit (5/day
          // on /api/chat + /api/coach/chat).
          kind = AiLimitKind.dailyMessageFree;
          fallbackMsg =
              "You've hit today's free-tier limit. Upgrade for "
              "unlimited chat.";
      }
      // Free-tier limits (both message + gpt-4o) push the paywall,
      // so the legacy dailyLimitReached bool stays true for those.
      final pushPaywall = kind == AiLimitKind.dailyMessageFree ||
          kind == AiLimitKind.gpt4oFreeDaily;
      throw AiException(
        serverMsg ?? fallbackMsg,
        retryable: false,
        dailyLimitReached: pushPaywall,
        limitKind: kind,
      );
    }
    if (res.statusCode == 429) {
      throw AiException(
        'Too many requests right now. Take a breath, try again soon.',
        retryable: true,
      );
    }
    if (res.statusCode >= 500) {
      throw AiException(
        'Mood8 is having a moment. Try again in a bit.',
        retryable: true,
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AiException(
        'Request failed (${res.statusCode}).',
        retryable: false,
      );
    }

    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is String) return {'message': decoded};
      throw const FormatException('unexpected JSON shape');
    } catch (e) {
      throw AiException('Got a confused response from the server.',
          retryable: false);
    }
  }

  String? _pickString(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return null;
  }

  Map<String, double>? _readIdentityScores(dynamic raw) {
    if (raw is! Map) return null;
    final result = <String, double>{};
    raw.forEach((k, v) {
      if (k is String && v is num) result[k] = v.toDouble();
    });
    return result.isEmpty ? null : result;
  }

  void close() => _client.close();
}

/// One habit the coach suggested. All optional fields are filled
/// when the model can; the client backfills sensible defaults.
class ProposedHabit {
  ProposedHabit({
    required this.title,
    this.icon,
    this.type,
    this.frequency,
    this.targetValue,
    this.targetUnit,
  });

  final String title;
  final String? icon;
  /// "yes_no" | "counter" | "duration"
  final String? type;
  /// "daily" | "weekdays" | "weekends" | "x_per_week"
  final String? frequency;
  final int? targetValue;
  final String? targetUnit;

  factory ProposedHabit.fromJson(Map<String, dynamic> json) => ProposedHabit(
        title: (json['title'] as String? ?? '').trim(),
        icon: json['icon'] as String?,
        type: json['type'] as String?,
        frequency: json['frequency'] as String?,
        targetValue: (json['target_value'] as num?)?.toInt(),
        targetUnit: json['target_unit'] as String?,
      );
}

/// Full proposal block the coach returns when it's ready to suggest
/// habits. Empty / malformed blocks resolve to `null` on the wire
/// and don't surface a card in the UI.
class ProposedHabits {
  ProposedHabits({
    required this.goal,
    required this.durationDays,
    required this.habits,
  });

  final String goal;
  final int durationDays;
  final List<ProposedHabit> habits;

  factory ProposedHabits.fromJson(Map<String, dynamic> json) => ProposedHabits(
        goal: (json['goal'] as String? ?? '').trim(),
        durationDays: (json['duration_days'] as num?)?.toInt() ?? 30,
        habits: ((json['habits'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProposedHabit.fromJson)
            .where((h) => h.title.isNotEmpty)
            .toList(),
      );
}

/// Wire-level response from POST /api/coach/chat. `proposed` is null
/// for ordinary back-and-forth turns and only populated when the
/// model decides the user has shared enough context to commit to
/// suggestions.
class CoachChatReply {
  CoachChatReply({
    required this.reply,
    this.proposed,
    this.freeUsed = 0,
    this.freeLimit = 0,
    this.remainingToday,
    this.remainingMonth,
    this.suggestionsUsed = 0,
    this.suggestionsLimit = 0,
    this.suggestionLimitReached = false,
  });

  factory CoachChatReply.fromJson(Map<String, dynamic> body) {
    final reply = body['reply'];
    final proposedRaw = body['proposed_habits'];
    return CoachChatReply(
      reply: reply is String ? reply : '',
      proposed: proposedRaw is Map<String, dynamic>
          ? ProposedHabits.fromJson(proposedRaw)
          : null,
      freeUsed: (body['free_messages_used'] as num?)?.toInt() ?? 0,
      freeLimit: (body['free_messages_limit'] as num?)?.toInt() ?? 0,
      remainingToday: (body['gpt4o_remaining_today'] as num?)?.toInt(),
      remainingMonth: (body['gpt4o_remaining_month'] as num?)?.toInt(),
      // Absent on an older server: no cap, nothing reached.
      suggestionsUsed: (body['suggestions_used'] as num?)?.toInt() ?? 0,
      suggestionsLimit: (body['suggestions_limit'] as num?)?.toInt() ?? 0,
      suggestionLimitReached: body['suggestion_limit_reached'] == true,
    );
  }

  final String reply;
  final ProposedHabits? proposed;
  /// Free-tier message counters (server echo). Both 0 for premium
  /// users — the client uses these to render "X of Y messages today".
  final int freeUsed;
  final int freeLimit;
  /// gpt-4o quota remaining for this user AFTER this call was
  /// counted. Null for anonymous callers (no counters). The client
  /// can render a subtle "N left today" hint when the numbers are
  /// low.
  final int? remainingToday;
  final int? remainingMonth;

  /// Daily AI habit suggestions (separate from the message limit).
  /// [suggestionsLimit] 0 = no cap. When [suggestionLimitReached] the
  /// reply is a normal chat turn with [proposed] null.
  final int suggestionsUsed;
  final int suggestionsLimit;
  final bool suggestionLimitReached;

  /// Suggestions left today; null when uncapped.
  int? get suggestionsLeft => suggestionsLimit <= 0
      ? null
      : (suggestionsLimit - suggestionsUsed).clamp(0, suggestionsLimit);
}
