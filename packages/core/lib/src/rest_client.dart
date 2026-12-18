import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'firebase_config.dart';
import 'repositories.dart';

/// جلسة Firebase Auth عبر REST (بدل مكتبة cloud_firestore غير المدعومة على ويندوز).
class RestSession {
  RestSession({
    required this.uid,
    required this.email,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAt,
  });
  final String uid;
  final String email;
  String idToken;
  String refreshToken;
  DateTime expiresAt;
}

class FirebaseRest {
  FirebaseRest({http.Client? client, this.apiKey = diwanApiKey, this.projectId = diwanProjectId, this.docsBase})
      : _http = client ?? http.Client();

  /// للاختبار على محاكي Firestore فقط (مثل http://127.0.0.1:8085/v1/projects/demo-x/databases/(default)/documents).
  final String? docsBase;

  final http.Client _http;
  final String apiKey;
  final String projectId;
  RestSession? session;

  /// عدد القراءات المحسوبة (وثيقة مُرجَعة = قراءة؛ استعلام العدّ = قراءة واحدة لكل 1000 فهرس تقريباً).
  int reads = 0;
  int requests = 0;

  Uri _auth(String path) =>
      Uri.parse('https://identitytoolkit.googleapis.com/v1/$path?key=$apiKey');
  String get _docs => docsBase ?? 'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents';

  Future<RestSession> signIn(String email, String password) async {
    final r = await _http.post(_auth('accounts:signInWithPassword'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'email': email, 'password': password, 'returnSecureToken': true}));
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200) {
      final m = (j['error']?['message'] ?? '').toString();
      throw AuthFailure(m.contains('NETWORK') ? 'تعذّر الاتصال بالخادم. تحقق من الإنترنت وأعد المحاولة.' : 'بيانات الدخول غير صحيحة');
    }
    return session = RestSession(
      uid: j['localId'] as String,
      email: email,
      idToken: j['idToken'] as String,
      refreshToken: j['refreshToken'] as String,
      expiresAt: DateTime.now().add(Duration(seconds: int.parse(j['expiresIn'] as String) - 60)),
    );
  }

  void signOut() => session = null;

  Future<String?> _token() async {
    final s = session;
    if (s == null) return null;
    if (DateTime.now().isAfter(s.expiresAt)) {
      final r = await _http.post(
          Uri.parse('https://securetoken.googleapis.com/v1/token?key=$apiKey'),
          headers: {'content-type': 'application/x-www-form-urlencoded'},
          body: {'grant_type': 'refresh_token', 'refresh_token': s.refreshToken});
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode != 200) {
        session = null;
        throw const AuthFailure('انتهت الجلسة. سجّل الدخول من جديد.');
      }
      s.idToken = j['id_token'] as String;
      s.refreshToken = j['refresh_token'] as String;
      s.expiresAt = DateTime.now().add(Duration(seconds: int.parse(j['expires_in'] as String) - 60));
    }
    return s.idToken;
  }

  Future<Map<String, String>> _headers() async {
    final t = await _token();
    return {'content-type': 'application/json', if (t != null) 'authorization': 'Bearer $t'};
  }

  /// وثيقة واحدة (قراءة واحدة). null إن لم توجد.
  Future<Map<String, dynamic>?> getDoc(String path) async {
    requests++;
    final r = await _http.get(Uri.parse('$_docs/$path'), headers: await _headers());
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw StateError('Firestore ${r.statusCode}: ${_msg(r.body)}');
    reads++;
    return decodeFields((jsonDecode(r.body) as Map)['fields'] as Map<String, dynamic>? ?? {});
  }

  /// صفحة من وثائق مجموعة كاملة (للتحميل الأول). تُحسب قراءة لكل وثيقة.
  Future<({List<Map<String, dynamic>> docs, String? next})> listPage(String collection, {String? pageToken, int pageSize = 300}) async {
    requests++;
    final u = Uri.parse('$_docs/$collection').replace(queryParameters: {'pageSize': '$pageSize', if (pageToken != null) 'pageToken': pageToken});
    final r = await _http.get(u, headers: await _headers());
    if (r.statusCode != 200) throw StateError('Firestore ${r.statusCode}: ${_msg(r.body)}');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final out = <Map<String, dynamic>>[];
    for (final d in (j['documents'] as List? ?? const [])) {
      reads++;
      final m = decodeFields((d['fields'] as Map<String, dynamic>?) ?? {});
      m['_id'] = (d['name'] as String).split('/').last;
      out.add(m);
    }
    return (docs: out, next: j['nextPageToken'] as String?);
  }

  /// استعادة جلسة محفوظة برمز التحديث (بلا كلمة مرور).
  Future<RestSession> restore(String refreshToken) async {
    final r = await _http.post(Uri.parse('https://securetoken.googleapis.com/v1/token?key=$apiKey'),
        headers: {'content-type': 'application/x-www-form-urlencoded'}, body: {'grant_type': 'refresh_token', 'refresh_token': refreshToken});
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200) throw const AuthFailure('انتهت الجلسة. سجّل الدخول من جديد.');
    return session = RestSession(uid: j['user_id'] as String, email: '', idToken: j['id_token'] as String, refreshToken: j['refresh_token'] as String, expiresAt: DateTime.now().add(Duration(seconds: int.parse(j['expires_in'] as String) - 60)));
  }

  /// عدد وثائق مجموعة باستعلام تجميعي (بلا تحميل الوثائق).
  Future<int> count(String collection) async {
    requests++;
    final r = await _http.post(Uri.parse('$_docs:runAggregationQuery'),
        headers: await _headers(),
        body: jsonEncode({
          'structuredAggregationQuery': {
            'structuredQuery': {'from': [{'collectionId': collection}]},
            'aggregations': [{'alias': 'n', 'count': {}}]
          }
        }));
    if (r.statusCode != 200) throw StateError('Firestore ${r.statusCode}: ${_msg(r.body)}');
    reads++; // تقدير محافظ: قراءة واحدة على الأقل
    final l = jsonDecode(r.body) as List;
    return int.parse(l.first['result']['aggregateFields']['n']['integerValue'].toString());
  }

  /// التحديث بالفرق: وثائق `_su` فيها أكبر من [after] (UTC)، مرتبة تصاعدياً.
  Future<List<Map<String, dynamic>>> changedSince(String collection, DateTime after, {int limit = 200}) async {
    requests++;
    final r = await _http.post(Uri.parse('$_docs:runQuery'),
        headers: await _headers(),
        body: jsonEncode({
          'structuredQuery': {
            'from': [{'collectionId': collection}],
            'where': {
              'fieldFilter': {
                'field': {'fieldPath': '_su'},
                'op': 'GREATER_THAN',
                'value': {'timestampValue': after.toUtc().toIso8601String()}
              }
            },
            'orderBy': [{'field': {'fieldPath': '_su'}, 'direction': 'ASCENDING'}],
            'limit': limit
          }
        }));
    if (r.statusCode != 200) throw StateError('Firestore ${r.statusCode}: ${_msg(r.body)}');
    final out = <Map<String, dynamic>>[];
    for (final e in jsonDecode(r.body) as List) {
      final d = e['document'];
      if (d == null) continue;
      reads++;
      final m = decodeFields(d['fields'] as Map<String, dynamic>? ?? {});
      m['_id'] = (d['name'] as String).split('/').last;
      out.add(m);
    }
    return out;
  }

  /// كتابة ذرّية (commit) على Firestore: كل العمليات تنجح معاً أو تفشل معاً. تُرمى [FirestoreWriteError] برمز الخطأ.
  Future<void> commit(List<FsWrite> writes) async {
    if (writes.isEmpty) return;
    requests++;
    final root = _docs;
    final r = await _http.post(Uri.parse('$root:commit'),
        headers: await _headers(), body: jsonEncode({'writes': [for (final w in writes) w.toJson(root.replaceFirst(RegExp(r'^https?://[^/]+/v1/'), ''))]}));
    if (r.statusCode != 200) {
      String status = '';
      try {
        status = (jsonDecode(r.body)['error']['status'] ?? '').toString();
      } catch (_) {}
      throw FirestoreWriteError(r.statusCode, status, _msg(r.body));
    }
  }

  /// استعلام عام: [where] (حقل == قيمة نصية) و[orderBy] تنازلي اختياري و[limit]. كل وثيقة مُرجَعة = قراءة.
  Future<List<Map<String, dynamic>>> queryDocs(String collection, {String? whereField, String? whereEq, String? gteField, String? gteValue, String? orderByDesc, int limit = 300}) async {
    requests++;
    final q = <String, dynamic>{
      'from': [{'collectionId': collection}],
      if (whereField != null) 'where': {'fieldFilter': {'field': {'fieldPath': whereField}, 'op': 'EQUAL', 'value': {'stringValue': whereEq}}}
      else if (gteField != null) 'where': {'fieldFilter': {'field': {'fieldPath': gteField}, 'op': 'GREATER_THAN_OR_EQUAL', 'value': {'stringValue': gteValue}}},
      if (orderByDesc != null) 'orderBy': [{'field': {'fieldPath': orderByDesc}, 'direction': 'DESCENDING'}],
      'limit': limit,
    };
    final r = await _http.post(Uri.parse('$_docs:runQuery'), headers: await _headers(), body: jsonEncode({'structuredQuery': q}));
    if (r.statusCode != 200) throw StateError('Firestore ${r.statusCode}: ${_msg(r.body)}');
    final out = <Map<String, dynamic>>[];
    for (final e in jsonDecode(r.body) as List) {
      final d = e['document'];
      if (d == null) continue;
      reads++;
      final m = decodeFields(d['fields'] as Map<String, dynamic>? ?? {});
      m['_id'] = (d['name'] as String).split('/').last;
      out.add(m);
    }
    return out;
  }

  static String _msg(String body) {
    try {
      return (jsonDecode(body)['error']['message'] ?? body).toString();
    } catch (_) {
      return body;
    }
  }

  void close() => _http.close();
}

class FirestoreWriteError implements Exception {
  FirestoreWriteError(this.http, this.status, this.message);
  final int http;
  /// مثل PERMISSION_DENIED أو ALREADY_EXISTS أو NOT_FOUND أو FAILED_PRECONDITION.
  final String status;
  final String message;
  bool get alreadyExists => status == 'ALREADY_EXISTS';
  bool get permissionDenied => status == 'PERMISSION_DENIED';
  bool get notFound => status == 'NOT_FOUND';
  @override
  String toString() => 'Firestore write $http $status: $message';
}

/// عملية كتابة واحدة ضمن commit. القيم تُمرَّر كقيم Dart عادية وتُنمَّط هنا.
class FsWrite {
  /// إنشاء مستند جديد فقط (يفشل بـ ALREADY_EXISTS إن وُجد): يستعمله سجل الحركات لضمان عدم التكرار.
  FsWrite.create(this.path, this.fields, {this.serverTime = const []})
      : mask = null,
        increments = const {},
        precondition = _Pre.notExists,
        delete = false;

  /// حذف مستند (يفشل إن لم يوجد).
  FsWrite.remove(this.path)
      : fields = const {},
        mask = null,
        increments = const {},
        serverTime = const [],
        precondition = _Pre.exists,
        delete = true;

  /// تعديل حقول مختارة فقط (updateMask) مع زيادات نسبية وختم زمن الخادم؛ [mustExist] يمنع إنشاء مستند ناقص.
  FsWrite.merge(this.path, {Map<String, dynamic> set = const {}, this.increments = const {}, this.serverTime = const [], bool mustExist = true, List<String> deleteFields = const []})
      : fields = set,
        mask = [...set.keys, ...deleteFields],
        precondition = mustExist ? _Pre.exists : _Pre.none,
        delete = false;

  final String path;
  final Map<String, dynamic> fields;
  final List<String>? mask;
  /// زيادة نسبية ذرّية (FieldValue.increment في الويب): لا تُكتب كمية مطلقة أبداً.
  final Map<String, int> increments;
  /// حقول تُختم بزمن الخادم (مثل _su).
  final List<String> serverTime;
  final _Pre precondition;
  final bool delete;

  Map<String, dynamic> toJson(String root) {
    final name = '$root/$path';
    final pre = switch (precondition) { _Pre.exists => {'exists': true}, _Pre.notExists => {'exists': false}, _Pre.none => null };
    if (delete) return {'delete': name, if (pre != null) 'currentDocument': pre};
    final transforms = [
      for (final e in increments.entries) {'fieldPath': e.key, 'increment': {'integerValue': '${e.value}'}},
      for (final f in serverTime) {'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'},
    ];
    return {
      'update': {'name': name, 'fields': {for (final e in fields.entries) e.key: encodeValue(e.value)}},
      if (mask != null) 'updateMask': {'fieldPaths': mask},
      if (transforms.isNotEmpty) 'updateTransforms': transforms,
      if (pre != null) 'currentDocument': pre,
    };
  }
}

enum _Pre { none, exists, notExists }

/// تنميط قيمة Dart إلى صيغة Firestore REST (عكس decodeValue).
Map<String, dynamic> encodeValue(dynamic v) {
  if (v == null) return {'nullValue': null};
  if (v is bool) return {'booleanValue': v};
  if (v is int) return {'integerValue': '$v'};
  if (v is double) return v == v.truncateToDouble() && v.abs() < 9e15 ? {'integerValue': '${v.toInt()}'} : {'doubleValue': v};
  if (v is num) return {'doubleValue': v.toDouble()};
  if (v is String) return {'stringValue': v};
  if (v is DateTime) return {'timestampValue': v.toUtc().toIso8601String()};
  if (v is List) return {'arrayValue': {'values': [for (final e in v) encodeValue(e)]}};
  if (v is Map) return {'mapValue': {'fields': {for (final e in v.entries) '${e.key}': encodeValue(e.value)}}};
  throw ArgumentError('unsupported Firestore value: ${v.runtimeType}');
}

/// تحويل قيم Firestore المُنمّطة إلى قيم Dart عادية.
Map<String, dynamic> decodeFields(Map<String, dynamic> f) =>
    f.map((k, v) => MapEntry(k, decodeValue(v as Map<String, dynamic>)));

dynamic decodeValue(Map<String, dynamic> v) {
  if (v.containsKey('stringValue')) return v['stringValue'];
  if (v.containsKey('integerValue')) return int.parse(v['integerValue'].toString());
  if (v.containsKey('doubleValue')) return (v['doubleValue'] as num).toDouble();
  if (v.containsKey('booleanValue')) return v['booleanValue'];
  if (v.containsKey('timestampValue')) return DateTime.parse(v['timestampValue'] as String);
  if (v.containsKey('nullValue')) return null;
  if (v.containsKey('mapValue')) return decodeFields((v['mapValue']['fields'] as Map<String, dynamic>?) ?? {});
  if (v.containsKey('arrayValue')) {
    return ((v['arrayValue']['values'] as List?) ?? const []).map((e) => decodeValue(e as Map<String, dynamic>)).toList();
  }
  return null;
}
