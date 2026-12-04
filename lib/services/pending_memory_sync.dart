import 'package:shared_preferences/shared_preferences.dart';

/// Persistent queue for local memories that still need server synchronization.
///
/// New queue entries are isolated by BEN account ID. Legacy unscoped entries
/// are exposed for owner-verified migration only; they are never assigned to
/// whichever account happens to be active.
final class PendingMemorySync {
  static const _legacyStorageKey = 'ben_pending_memory_sync_ids';

  String _storageKey(int userId) => 'ben_pending_memory_sync_ids_user_$userId';

  Future<Set<String>> ids({required int userId}) async {
    _validateUserId(userId);
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_storageKey(userId)) ?? const <String>[]).toSet();
  }

  Future<void> add(String memoryId, {required int userId}) async {
    _validateUserId(userId);
    final id = memoryId.trim();
    if (id.isEmpty) throw ArgumentError('Geçerli anı kimliği gerekli.');
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKey(userId);
    final current = (prefs.getStringList(key) ?? const <String>[]).toSet();
    current.add(id);
    await prefs.setStringList(key, current.toList()..sort());
  }

  Future<void> remove(String memoryId, {required int userId}) async {
    _validateUserId(userId);
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKey(userId);
    final current = (prefs.getStringList(key) ?? const <String>[]).toSet();
    if (!current.remove(memoryId)) return;
    await prefs.setStringList(key, current.toList()..sort());
  }

  /// Returns legacy IDs without assigning their owner.
  Future<Set<String>> legacyIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_legacyStorageKey) ?? const <String>[]).toSet();
  }

  Future<void> removeLegacy(String memoryId) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_legacyStorageKey) ?? const <String>[]).toSet();
    if (!current.remove(memoryId)) return;
    await prefs.setStringList(_legacyStorageKey, current.toList()..sort());
  }

  /// Migrates a legacy ID only after the caller confirms its stored owner.
  Future<void> migrateLegacy({
    required int userId,
    required Future<bool> Function(String memoryId) isOwnedByUser,
  }) async {
    _validateUserId(userId);
    for (final id in await legacyIds()) {
      if (!await isOwnedByUser(id)) continue;
      await add(id, userId: userId);
      await removeLegacy(id);
    }
  }

  void _validateUserId(int userId) {
    if (userId <= 0) throw ArgumentError('Geçerli hesap kimliği gerekli.');
  }
}
