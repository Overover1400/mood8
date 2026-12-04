import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'auth_service.dart';

/// Thrown on a non-2xx from `/api/classes`. [message] is shown to the user.
class ClassError implements Exception {
  ClassError(this.statusCode, this.message);
  final int statusCode;
  final String message;
  @override
  String toString() => message;
}

DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

class ClassSummary {
  ClassSummary.fromJson(Map<String, dynamic> j)
      : id = _int(j['id']),
        name = j['name'] as String? ?? '',
        isTeacher = j['role'] == 'teacher',
        teacherName = j['teacher_name'] as String? ?? '',
        memberCount = _int(j['member_count']),
        joinCode = j['join_code'] as String?,
        digestEnabled = j['digest_enabled'] == true,
        joinUrl = j['join_url'] as String?;

  final int id;
  final String name;
  final bool isTeacher;
  final String teacherName;
  final int memberCount;
  final String? joinCode;
  final String? joinUrl;
  final bool digestEnabled;
}

/// Someone on the imported class list who has not joined yet.
class ClassInvitee {
  ClassInvitee.fromJson(Map<String, dynamic> j)
      : id = _int(j['id']),
        name = j['name'] as String? ?? '';
  final int id;
  final String name;
}

/// How the rest of an assignment spreads over the days until it is due.
({int days, int perDay}) spreadOver(int remaining, DateTime due,
    {DateTime? now}) {
  final t = now ?? DateTime.now();
  final left = DateTime.utc(due.year, due.month, due.day)
          .difference(DateTime.utc(t.year, t.month, t.day))
          .inDays +
      1;
  final days = left < 1 ? 1 : left;
  return (days: days, perDay: (remaining / days).ceil());
}

/// One learner's standing on one assignment, as computed by the server.
class ClassProgress {
  ClassProgress.fromJson(Map<String, dynamic> j)
      : logged = _int(j['logged']),
        loggedByDeadline = _int(j['logged_by_deadline']),
        loggedAfterDeadline = _int(j['logged_after_deadline']),
        stillDue = _int(j['still_due']),
        shortSessions = _int(j['short_sessions']),
        shortSessionToday = j['short_session_today'] == true,
        pickedUpLater = _int(j['picked_up_later']),
        lastLoggedAt = _date(j['last_logged_at']),
        status = j['status'] as String? ?? 'not_started';

  final int logged;
  final int loggedByDeadline;
  final int loggedAfterDeadline;
  final int stillDue;
  final int shortSessions;
  final bool shortSessionToday;
  final int pickedUpLater;
  final DateTime? lastLoggedAt;
  final String status;

  String get statusLabel => switch (status) {
        'done' => 'Done on time',
        'done_late' => 'Done late',
        'overdue' => 'Overdue',
        'started' => 'Started',
        _ => 'Not started',
      };
}

class ClassAssignment {
  ClassAssignment.fromJson(Map<String, dynamic> j)
      : id = _int(j['id']),
        title = j['title'] as String? ?? '',
        instructions = j['instructions'] as String? ?? '',
        target = _int(j['target']),
        unit = j['unit'] as String? ?? '',
        shortTarget = (j['short_target'] as num?)?.toInt(),
        shortNote = j['short_note'] as String? ?? '',
        dueAt = _date(j['due_at']) ?? DateTime.now(),
        mine = j['mine'] is Map<String, dynamic>
            ? ClassProgress.fromJson(j['mine'] as Map<String, dynamic>)
            : null;

  final int id;
  final String title;
  final String instructions;
  final int target;
  final String unit;
  final int? shortTarget;
  final String shortNote;
  final DateTime dueAt;
  final ClassProgress? mine;
}

class ClassMemberInfo {
  ClassMemberInfo.fromJson(Map<String, dynamic> j)
      : userId = _int(j['user_id']),
        name = j['name'] as String? ?? 'Member';
  final int userId;
  final String name;
}

class ClassDetail {
  ClassDetail.fromJson(Map<String, dynamic> j)
      : summary = ClassSummary.fromJson(j),
        assignments = [
          for (final a in (j['assignments'] as List? ?? const []))
            ClassAssignment.fromJson(a as Map<String, dynamic>),
        ],
        members = [
          for (final m in (j['members'] as List? ?? const []))
            ClassMemberInfo.fromJson(m as Map<String, dynamic>),
        ],
        notJoined = [
          for (final m in (j['not_joined'] as List? ?? const []))
            ClassInvitee.fromJson(m as Map<String, dynamic>),
        ];

  /// True when this came from the copy kept on the device.
  bool offline = false;
  final List<ClassInvitee> notJoined;
  final ClassSummary summary;
  final List<ClassAssignment> assignments;
  final List<ClassMemberInfo> members;
}

class ClassReportRow {
  ClassReportRow.fromJson(Map<String, dynamic> j)
      : userId = _int(j['user_id']),
        name = j['name'] as String? ?? 'Member',
        flags = [
          for (final f in (j['flags'] as List? ?? const []))
            (f as Map)['label'] as String? ?? '',
        ],
        followedUpAt = _date(j['followed_up_at']),
        progress = ClassProgress.fromJson(j);
  final int userId;
  final List<String> flags;
  final DateTime? followedUpAt;
  final String name;
  final ClassProgress progress;
}

class ClassReport {
  ClassReport.fromJson(Map<String, dynamic> j)
      : rows = [
          for (final r in (j['learners'] as List? ?? const []))
            ClassReportRow.fromJson(r as Map<String, dynamic>),
        ],
        learners = _int((j['totals'] as Map?)?['learners']),
        done = _int((j['totals'] as Map?)?['done']),
        notStarted = _int((j['totals'] as Map?)?['not_started']),
        usedShortSession = _int((j['totals'] as Map?)?['used_short_session']),
        needsFollowUp = _int((j['totals'] as Map?)?['needs_follow_up']),
        notJoined = [
          for (final n in (j['not_joined'] as List? ?? const [])) '$n',
        ];

  final int needsFollowUp;
  final List<String> notJoined;

  final List<ClassReportRow> rows;
  final int learners;
  final int done;
  final int notStarted;
  final int usedShortSession;
}

class ClassPreview {
  ClassPreview.fromJson(Map<String, dynamic> j)
      : id = _int(j['id']),
        name = j['name'] as String? ?? '',
        teacherName = j['teacher_name'] as String? ?? '',
        alreadyMember = j['already_member'] == true;
  final int id;
  final String name;
  final String teacherName;
  final bool alreadyMember;
}

/// HTTP wrapper around `/api/classes/*`.
class ClassService {
  ClassService._();
  static final ClassService _instance = ClassService._();
  factory ClassService() => _instance;

  static const String _base = 'https://mood8.app/api/classes';
  static const Duration _timeout = Duration(seconds: 20);

  http.Client _client = http.Client();

  /// Swap the transport in tests. Production never calls this.
  @visibleForTesting
  set client(http.Client c) => _client = c;

  Future<http.Response> _request(String method, String path,
      [Map<String, dynamic>? body]) async {
    final token = AuthService().token;
    final req = http.Request(method, Uri.parse('$_base$path'));
    req.headers['content-type'] = 'application/json';
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(
          await _client.send(req).timeout(_timeout));
    } catch (_) {
      throw ClassError(0, 'Couldn\'t reach Mood8. Check your connection.');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return res;
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {}
    if (res.statusCode == 401) {
      unawaited(AuthService().logout());
      throw ClassError(401, 'Your session has expired. Please sign in again.');
    }
    final detail = decoded is Map ? decoded['detail'] : null;
    throw ClassError(res.statusCode,
        detail is String ? detail : 'Something went wrong. Please try again.');
  }

  Future<Map<String, dynamic>> _send(String method, String path,
      [Map<String, dynamic>? body]) async {
    final res = await _request(method, path, body);
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return <String, dynamic>{};
  }

  // ── Offline copy and queue ──────────────────────────────────────────
  // Keys carry the account id, so one account never sees another's classes.

  String get _who => AuthService().currentUser?.id ?? 'none';
  String _cacheKey(String path) => 'mood8.class.cache.$_who.$path';
  String get _queueKey => 'mood8.class.queue.$_who';
  bool _flushing = false;

  /// GET, keeping a copy so a learner can still see and log work offline.
  Future<({Map<String, dynamic> json, bool offline})> _cached(
      String path) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final j = await _send('GET', path);
      await prefs.setString(_cacheKey(path), jsonEncode(j));
      return (json: j, offline: false);
    } on ClassError catch (e) {
      final saved = prefs.getString(_cacheKey(path));
      if (e.statusCode != 0 || saved == null) rethrow;
      return (json: jsonDecode(saved) as Map<String, dynamic>, offline: true);
    }
  }

  Future<List<Map<String, dynamic>>> _queue() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final s in prefs.getStringList(_queueKey) ?? const <String>[])
        jsonDecode(s) as Map<String, dynamic>,
    ];
  }

  Future<void> _storeQueue(List<Map<String, dynamic>> q) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_queueKey, [for (final e in q) jsonEncode(e)]);
  }

  /// Amount logged offline and not yet received, per assignment id.
  Future<Map<int, int>> pending() async {
    final out = <int, int>{};
    for (final e in await _queue()) {
      final id = _int(e['assignment_id']);
      out[id] = (out[id] ?? 0) + _int(e['amount']);
    }
    return out;
  }

  /// Sends entries made offline. Safe to call at any time.
  Future<void> flushQueue() async {
    if (_flushing) return;
    _flushing = true;
    try {
      for (final e in await _queue()) {
        try {
          await _send(
              'POST',
              '/${e['class_id']}/assignments/${e['assignment_id']}/log',
              {
                'amount': e['amount'],
                'client_id': e['client_id'],
                'logged_at': e['logged_at'],
              });
        } on ClassError catch (err) {
          // Offline, signed out or server trouble: keep it for later.
          if (err.statusCode == 0 ||
              err.statusCode == 401 ||
              err.statusCode >= 500) {
            break;
          }
          // Anything else (class left, assignment deleted) will never work.
        }
        await _storeQueue([
          for (final q in await _queue())
            if (q['client_id'] != e['client_id']) q,
        ]);
      }
    } finally {
      _flushing = false;
    }
  }

  Future<({int added, int alreadyListed, int skipped})> importRoster(
      int classId, String csv) async {
    final j = await _send('POST', '/$classId/roster', {'csv': csv});
    return (
      added: _int(j['added']),
      alreadyListed: _int(j['already_listed']),
      skipped: _int(j['skipped']),
    );
  }

  Future<void> removeInvitee(int classId, int entryId) =>
      _send('DELETE', '/$classId/roster/$entryId');

  Future<void> setDigest(int classId, bool on) =>
      _send('PATCH', '/$classId', {'digest_enabled': on});

  Future<void> setFollowedUp(
          int classId, int assignmentId, int userId, bool done) =>
      _send(done ? 'POST' : 'DELETE',
          '/$classId/assignments/$assignmentId/follow-up/$userId');

  /// Timestamped records as CSV: one class for its teacher, or (no id) the
  /// signed-in learner's own.
  Future<Uint8List> recordsCsv([int? classId]) async => (await _request(
          'GET', classId == null ? '/records.csv' : '/$classId/records.csv'))
      .bodyBytes;

  Future<({List<ClassSummary> teaching, List<ClassSummary> learning})>
      mine() async {
    await flushQueue();
    final j = (await _cached('')).json;
    List<ClassSummary> list(Object? v) => [
          for (final c in (v as List? ?? const []))
            ClassSummary.fromJson(c as Map<String, dynamic>),
        ];
    return (teaching: list(j['teaching']), learning: list(j['learning']));
  }

  Future<ClassSummary> create(String name) async =>
      ClassSummary.fromJson(await _send('POST', '', {'name': name}));

  Future<ClassPreview> preview(String code) async => ClassPreview.fromJson(
      await _send('GET', '/preview/${Uri.encodeComponent(code.trim())}'));

  /// [consent] must be true: the user has been told what the teacher sees.
  Future<ClassSummary> join(String code, {required bool consent}) async =>
      ClassSummary.fromJson(await _send(
          'POST', '/join', {'code': code.trim(), 'consent': consent}));

  Future<ClassDetail> detail(int id) async {
    await flushQueue();
    final r = await _cached('/$id');
    return ClassDetail.fromJson(r.json)..offline = r.offline;
  }

  Future<void> deleteClass(int id) => _send('DELETE', '/$id');

  Future<void> leave(int id) => _send('POST', '/$id/leave');

  Future<void> removeMember(int id, int userId) =>
      _send('DELETE', '/$id/members/$userId');

  Future<void> createAssignment(
    int classId, {
    required String title,
    required String instructions,
    required int target,
    required String unit,
    int? shortTarget,
    required String shortNote,
    required DateTime dueAt,
  }) =>
      _send('POST', '/$classId/assignments', {
        'title': title,
        'instructions': instructions,
        'target': target,
        'unit': unit,
        'short_target': ?shortTarget,
        'short_note': shortNote,
        'due_at': dueAt.toUtc().toIso8601String(),
      });

  Future<void> deleteAssignment(int classId, int assignmentId) =>
      _send('DELETE', '/$classId/assignments/$assignmentId');

  Future<void> takeShortSession(int classId, int assignmentId) =>
      _send('POST', '/$classId/assignments/$assignmentId/short');

  /// False when offline: the entry is kept with its own time and sent later.
  Future<bool> logWork(int classId, int assignmentId, int amount) async {
    final entry = <String, dynamic>{
      'amount': amount,
      'client_id': const Uuid().v4(),
      'logged_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await _send('POST', '/$classId/assignments/$assignmentId/log', entry);
      return true;
    } on ClassError catch (e) {
      if (e.statusCode != 0) rethrow;
      await _storeQueue([
        ...await _queue(),
        {...entry, 'class_id': classId, 'assignment_id': assignmentId},
      ]);
      return false;
    }
  }

  Future<void> undoLastLog(int classId, int assignmentId) =>
      _send('DELETE', '/$classId/assignments/$assignmentId/log/last');

  Future<ClassReport> report(int classId, int assignmentId) async =>
      ClassReport.fromJson(
          await _send('GET', '/$classId/assignments/$assignmentId/report'));
}
