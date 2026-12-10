import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'hd_media.dart';

/// One item of a saved post: enough to probe the file again.
class PendingItem {
  const PendingItem({required this.path, required this.name, this.start, this.end, this.clipNumber, this.caption});

  final String path;
  final String name;
  final Duration? start;
  final Duration? end;
  final int? clipNumber;
  final String? caption;

  factory PendingItem.fromSource(HdPostSource s) => PendingItem(
        path: s.info.filePath,
        name: s.info.fileName,
        start: s.start,
        end: s.end,
        clipNumber: s.clipNumber,
        caption: s.caption,
      );

  Map<String, Object?> toJson() => {
        'path': path,
        'name': name,
        'startMs': start?.inMilliseconds,
        'endMs': end?.inMilliseconds,
        'clip': clipNumber,
        'caption': caption,
      };

  static PendingItem fromJson(Map<String, Object?> j) {
    Duration? ms(Object? v) => v is num ? Duration(milliseconds: v.toInt()) : null;
    return PendingItem(
      path: j['path'] as String,
      name: j['name'] as String,
      start: ms(j['startMs']),
      end: ms(j['endMs']),
      clipNumber: (j['clip'] as num?)?.toInt(),
      caption: j['caption'] as String?,
    );
  }
}

/// A post that was in progress when the app last stopped: the items not
/// yet sent ([items] from [index] on), plus the next item's prepared file
/// and upload if they were done. Items already sent are never sent again.
class PendingPost {
  const PendingPost({
    required this.items,
    required this.index,
    required this.savedAt,
    this.preparedPath,
    this.preparedType,
    this.preparedSize,
    this.objectKey,
  });

  final List<PendingItem> items;
  final int index;
  final DateTime savedAt;
  final String? preparedPath;
  final String? preparedType;
  final int? preparedSize;
  final String? objectKey;

  List<PendingItem> get remaining => items.sublist(index.clamp(0, items.length));

  /// The prepared file of the next item, if it still exists.
  PreparedMedia? get prepared {
    final path = preparedPath;
    if (path == null || preparedType == null || preparedSize == null || !File(path).existsSync()) return null;
    return PreparedMedia(path: path, contentType: preparedType!, sizeBytes: preparedSize!);
  }

  PendingPost copyWith({int? index, PreparedMedia? prepared, String? objectKey, bool clearPrepared = false}) =>
      PendingPost(
        items: items,
        index: index ?? this.index,
        savedAt: DateTime.now(),
        preparedPath: clearPrepared ? null : (prepared?.path ?? preparedPath),
        preparedType: clearPrepared ? null : (prepared?.contentType ?? preparedType),
        preparedSize: clearPrepared ? null : (prepared?.sizeBytes ?? preparedSize),
        objectKey: clearPrepared ? null : (objectKey ?? this.objectKey),
      );

  Map<String, Object?> toJson() => {
        'items': [for (final i in items) i.toJson()],
        'index': index,
        'savedAt': savedAt.toIso8601String(),
        'preparedPath': preparedPath,
        'preparedType': preparedType,
        'preparedSize': preparedSize,
        'objectKey': objectKey,
      };

  static PendingPost? fromJson(Map<String, Object?> j) {
    try {
      return PendingPost(
        items: [for (final i in j['items'] as List) PendingItem.fromJson((i as Map).cast<String, Object?>())],
        index: (j['index'] as num).toInt(),
        savedAt: DateTime.parse(j['savedAt'] as String),
        preparedPath: j['preparedPath'] as String?,
        preparedType: j['preparedType'] as String?,
        preparedSize: (j['preparedSize'] as num?)?.toInt(),
        objectKey: j['objectKey'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Keeps the in-progress post on the phone so it can be finished after the
/// app is closed or killed mid-post. Cleared whenever the flow ends on its
/// own or the user leaves it.
class PendingPostStore {
  PendingPostStore._();
  static final instance = PendingPostStore._();

  static const _key = 'pending_post';

  /// Older saves aren't offered: uploads expire and temp files are cleaned
  /// after 24 hours.
  static const maxAge = Duration(hours: 12);

  PendingPost? _current;

  Future<void> begin(List<HdPostSource> sources) =>
      _save(PendingPost(items: [for (final s in sources) PendingItem.fromSource(s)], index: 0, savedAt: DateTime.now()));

  Future<void> prepared(PreparedMedia media) => _update((p) => p.copyWith(prepared: media));

  Future<void> uploaded(String objectKey) => _update((p) => p.copyWith(objectKey: objectKey));

  /// Item [index] was sent: never resend it.
  Future<void> sent(int index) => _update((p) => p.copyWith(index: index + 1, clearPrepared: true));

  Future<void> clear() async {
    _current = null;
    (await SharedPreferences.getInstance()).remove(_key);
  }

  /// The saved post if there's something left to send and it's recent
  /// enough; otherwise clears it and returns null.
  Future<PendingPost?> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    final post = raw == null ? null : PendingPost.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    final stale = post == null ||
        post.remaining.isEmpty ||
        DateTime.now().difference(post.savedAt) > maxAge ||
        !post.remaining.any((i) => File(i.path).existsSync());
    if (stale) {
      if (raw != null) await clear();
      return null;
    }
    return post;
  }

  Future<void> _update(PendingPost Function(PendingPost) change) async {
    final p = _current;
    if (p != null) await _save(change(p));
  }

  Future<void> _save(PendingPost post) async {
    _current = post;
    (await SharedPreferences.getInstance()).setString(_key, jsonEncode(post.toJson()));
  }
}
