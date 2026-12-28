// Uploads a book's queued events and downloads the ones made on other phones.
// The server keeps each book as an append-only event log addressed by its sync code
// (Supabase RPCs debts_push / debts_pull). With no internet the events just stay queued.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'store.dart';

/// Uploads queued events (only those in [only], when given) and downloads new ones.
typedef SyncFn = Future<bool> Function(Store store, String key, {Set<String>? only});

/// Whether the server has a book with this code; tests pass a fake.
typedef ExistsFn = Future<bool> Function(String code);

const _api = 'https://axncazensmjdqpczvzwf.supabase.co/rest/v1/rpc';
const _key = 'sb_publishable_7hGIGHFa1mcWPMI8mEZKGw_-wgkkSYT';
const _timeout = Duration(seconds: 15);

Future<dynamic> _call(http.Client c, String fn, String code, Map<String, dynamic> body) async {
  if (!validSyncCode(code)) throw ArgumentError('Invalid sync code');
  final r = await c
      .post(Uri.parse('$_api/$fn'),
          headers: {'apikey': _key, 'authorization': 'Bearer $_key', 'content-type': 'application/json', 'x-yawmi-token': code},
          body: jsonEncode(body))
      .timeout(_timeout);
  if (r.statusCode != 200) throw http.ClientException('Sync request failed (${r.statusCode})');
  return jsonDecode(utf8.decode(r.bodyBytes));
}

bool _wellFormed(dynamic e) =>
    e is Map && e['id'] is String && e['at'] is String && e['t'] is String;

/// One round: upload what's queued (or only the events in [only]), then download what's new.
/// Returns whether the book changed from downloaded events. Throws when offline; the queue
/// is then left as it was.
Future<bool> syncBook(Store store, String key, {Set<String>? only, http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    return await _round(c, store, key, only);
  } finally {
    if (client == null) c.close();
  }
}

Future<bool> _round(http.Client c, Store store, String key, Set<String>? only) async {
  final s = store.saved(key)!;
  if (!s.consent) return false;
  if (!s.everSynced) { s.everSynced = true; await store.save(); }
  final queued = s.queue.where((e) => only == null || only.contains(e['id'])).toList();
  for (var i = 0; i < queued.length; i += 200) {
    final part = queued.sublist(i, i + 200 > queued.length ? queued.length : i + 200);
    await _call(c, 'yawmi_v2_push', s.sync, {'p_events': part});
    s.pending.removeAll([for (final e in part) e['id']]);
    await store.save();
  }
  var changed = false;
  while (true) {
    final r = await _call(c, 'yawmi_v2_pull', s.sync, {'p_after': s.after}) as Map;
    if (r['seq'] is! int || r['events'] is! List || (r['events'] as List).isNotEmpty && (r['seq'] as int) <= s.after) throw StateError('Invalid sync response');
    final events = [for (final e in r['events'] as List) if (_wellFormed(e)) Map<String, dynamic>.from(e)];
    changed = store.merge(key, events) || changed;
    s.after = r['seq'] as int;
    await store.save();
    if ((r['events'] as List).length < 1000) return changed;
  }
}

/// Whether the server already has a book with this [code] (made on another phone).
/// Throws when offline.
Future<bool> bookExists(String code, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await _call(c, 'yawmi_v2_pull', code, {'p_after': 0}) as Map;
    return (r['events'] as List).isNotEmpty;
  } finally {
    if (client == null) c.close();
  }
}

/// Permanently remove synced history. Do not clear local data until success is confirmed.
Future<void> deleteRemoteBook(String code, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    if (await _call(c, 'yawmi_v2_delete', code, {}) != true) {
      throw StateError('Deletion was not confirmed');
    }
  } finally {
    if (client == null) c.close();
  }
}
