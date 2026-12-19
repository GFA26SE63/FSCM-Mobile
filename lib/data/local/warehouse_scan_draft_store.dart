import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fscm_mobile/data/repositories/auth_repository.dart';

/// Unsaved warehouse scan work (factory carton counts, transfer receipt
/// exceptions) so leaving the screen or killing the app does not lose it.
///
/// Convenience only: the Backend re-validates every code on submit. Drafts
/// expire after [maxAge]; callers pass the document version and a stale draft
/// is dropped.
class WarehouseScanDraftStore {
  WarehouseScanDraftStore(this.ownerId);

  static const Duration maxAge = Duration(days: 7);
  final String ownerId;

  String _key(String scope) =>
      'fscm.wk_scan_draft.v1.${Uri.encodeComponent(ownerId)}.${Uri.encodeComponent(scope)}';

  Future<Map<String, dynamic>?> read(String scope, Object? version) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(scope));
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.parse(json['savedAt'] as String);
      if ('${json['version']}' != '$version' ||
          DateTime.now().difference(savedAt) > maxAge) {
        await prefs.remove(_key(scope));
        return null;
      }
      return json['data'] as Map<String, dynamic>;
    } on Object {
      await prefs.remove(_key(scope));
      return null;
    }
  }

  Future<void> save(
      String scope, Object? version, Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key(scope),
        jsonEncode({
          'version': '$version',
          'savedAt': DateTime.now().toIso8601String(),
          'data': data,
        }));
  }

  Future<void> clear(String scope) async =>
      (await SharedPreferences.getInstance()).remove(_key(scope));
}

final warehouseScanDraftStoreProvider = Provider<WarehouseScanDraftStore>(
    (ref) => WarehouseScanDraftStore(ref.watch(currentUserProvider)?.id ?? ''));
