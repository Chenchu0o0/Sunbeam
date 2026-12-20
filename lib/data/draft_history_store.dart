import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DraftEntryKind {
  draft('草稿'),
  voice('语音'),
  sent('已发送');

  final String label;
  const DraftEntryKind(this.label);

  static DraftEntryKind fromName(String? name) {
    for (final k in DraftEntryKind.values) {
      if (k.name == name) return k;
    }
    return DraftEntryKind.draft;
  }
}

class DraftHistoryEntry {
  final String id;
  final String text;
  final DraftEntryKind kind;
  final DateTime createdAt;

  const DraftHistoryEntry({
    required this.id,
    required this.text,
    required this.kind,
    required this.createdAt,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'text': text,
        'kind': kind.name,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory DraftHistoryEntry.fromJson(Map<String, Object?> json) =>
      DraftHistoryEntry(
        id: json['id'] as String? ?? '',
        text: json['text'] as String? ?? '',
        kind: DraftEntryKind.fromName(json['kind'] as String?),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (json['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// 防丢草稿与语音转写历史库（本地持久化，保留最近 100 条）
class DraftHistoryStore extends ChangeNotifier {
  static final DraftHistoryStore instance = DraftHistoryStore._();
  static const String _storageKey = 'sunbeam.v1.draft_history';
  static const String _activeDraftKey = 'sunbeam.v1.active_draft';
  static const int _maxEntries = 100;

  final List<DraftHistoryEntry> _entries = [];
  String _activeDraft = '';
  SharedPreferences? _prefs;

  DraftHistoryStore._();

  List<DraftHistoryEntry> get entries => List.unmodifiable(_entries);
  String get activeDraft => _activeDraft;

  Future<void> initialize({SharedPreferences? prefs}) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _activeDraft = _prefs!.getString(_activeDraftKey) ?? '';
    final raw = _prefs!.getString(_storageKey);
    _entries.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final item in list.whereType<Map>()) {
            final entry =
                DraftHistoryEntry.fromJson(item.cast<String, Object?>());
            if (entry.text.trim().isNotEmpty) {
              _entries.add(entry);
            }
          }
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> setActiveDraft(String text) async {
    if (_activeDraft == text) return;
    _activeDraft = text;
    await _prefs?.setString(_activeDraftKey, text);
  }

  Future<void> record(String text, DraftEntryKind kind) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (_entries.isNotEmpty &&
        _entries.first.text == trimmed &&
        _entries.first.kind == kind) {
      return;
    }
    _entries.insert(
      0,
      DraftHistoryEntry(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        text: trimmed,
        kind: kind,
        createdAt: DateTime.now(),
      ),
    );
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> deleteById(String id) async {
    _entries.removeWhere((e) => e.id == id);
    await _persist();
    notifyListeners();
  }

  Future<void> clearAll() async {
    _entries.clear();
    await _persist();
    notifyListeners();
  }

  List<DraftHistoryEntry> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return entries;
    return _entries
        .where((e) => e.text.toLowerCase().contains(q))
        .toList(growable: false);
  }

  Future<void> _persist() async {
    final jsonStr =
        jsonEncode(_entries.map((e) => e.toJson()).toList(growable: false));
    await _prefs?.setString(_storageKey, jsonStr);
  }
}
