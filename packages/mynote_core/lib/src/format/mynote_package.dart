/// The `.mynote` package: a ZIP (media entries stored, the others deflated)
/// holding
///
/// - `manifest.json`: `{"format": "mynote", "format_version": "1.0",
///   "generator": "Mynote VERSION"}`
/// - `main.json`: the snapshot (see `snapshot_json.dart`)
/// - `history/ops.jsonl`: one op JSON per line, in log order
/// - `Data/<identifier>`: media, flat, keyed by resource identifier
/// - `Fonts/`: reserved for embedded fonts; entries there are kept
///
/// Any other entry, directory entries included, is kept as it is and
/// written back unchanged.
///
/// Media ids and other entry names must be safe relative paths: no `..`
/// segment, no backslash, no leading `/` and no drive prefix such as `C:`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:meta/meta.dart';

import '../crdt/clock.dart';
import '../crdt/doc_store.dart';
import '../crdt/ops.dart';
import '../edit/editor.dart';
import '../ids.dart';
import '../model/projection.dart';
import '../model/seed.dart';
import 'snapshot_json.dart';

/// The version of this package, written as the manifest's `generator`.
const kMynoteCoreVersion = '0.1.0';

/// The largest declared uncompressed size of one entry [decodeMynote]
/// accepts by default: 2 GiB.
const kMaxMynoteEntrySize = 2 * 1024 * 1024 * 1024;

/// The largest declared uncompressed size of all entries together
/// [decodeMynote] accepts by default: 4 GiB.
const kMaxMynoteTotalSize = 4 * 1024 * 1024 * 1024;

const _manifestName = 'manifest.json';
const _mainName = 'main.json';
const _opsName = 'history/ops.jsonl';
const _dataPrefix = 'Data/';
const _formatId = 'mynote';

/// A `.mynote` format version, `major.minor`.
///
/// Readers open any version with the same major and refuse a higher major.
///
/// Within a major version only additions that older readers can carry
/// along unread are allowed: new properties, node types and object
/// variants (kept as unknown data and written back). The op-log grammar is
/// closed: a new op kind or a new field on an `history/ops.jsonl` line
/// requires a major version bump, and a reader fails with
/// [MynoteFormatException] on an op it does not know.
@immutable
final class FormatVersion {
  const FormatVersion(this.major, this.minor);

  /// The version this library writes.
  static const current = FormatVersion(1, 0);

  final int major;
  final int minor;

  /// Parses `"<major>.<minor>"`; throws [FormatException] otherwise.
  factory FormatVersion.parse(String s) {
    final m = RegExp(r'^(\d+)\.(\d+)$').firstMatch(s);
    if (m == null) throw FormatException('Bad format version', s);
    return FormatVersion(int.parse(m[1]!), int.parse(m[2]!));
  }

  @override
  bool operator ==(Object other) =>
      other is FormatVersion && other.major == major && other.minor == minor;

  @override
  int get hashCode => Object.hash(major, minor);

  @override
  String toString() => '$major.$minor';
}

/// A `.mynote` file whose major format version is newer than this reader.
final class UnsupportedFormatVersion implements Exception {
  const UnsupportedFormatVersion(this.found);

  final FormatVersion found;

  @override
  String toString() =>
      'UnsupportedFormatVersion: file is format $found, '
      'this reader supports ${FormatVersion.current.major}.x';
}

/// An open `.mynote` document: its store, media and any package entries this
/// version does not interpret.
final class MynoteDocument {
  /// Throws [ArgumentError] if a [media] identifier is empty or ends in `/`, a [media]
  /// identifier or [extraEntries] name is not a safe relative path (see
  /// the library docs), an [extraEntries] name would collide with the
  /// package layout (`manifest.json`, `main.json`, `history/ops.jsonl`,
  /// `Data/...`; directory entries such as `Data/` itself are allowed), or
  /// a directory entry (a name ending in `/`) holds bytes.
  MynoteDocument({
    required this.store,
    Map<String, Uint8List> media = const {},
    this.version = FormatVersion.current,
    Map<String, Uint8List> extraEntries = const {},
  }) : media = Map.unmodifiable(media),
       extraEntries = Map.unmodifiable(extraEntries) {
    for (final id in media.keys) {
      if (id.isEmpty || id.endsWith('/')) {
        throw ArgumentError.value(id, 'media', 'empty or directory identifier');
      }
      if (_unsafeReason(id) case final reason?) {
        throw ArgumentError.value(id, 'media', reason);
      }
    }
    for (final MapEntry(key: name, :value) in extraEntries.entries) {
      if (_unsafeReason(name) case final reason?) {
        throw ArgumentError.value(name, 'extraEntries', reason);
      }
      if (_isReserved(name)) {
        throw ArgumentError.value(name, 'extraEntries', 'reserved entry name');
      }
      if (name.endsWith('/') && value.isNotEmpty) {
        throw ArgumentError.value(
          name,
          'extraEntries',
          'a directory entry holds no bytes',
        );
      }
    }
  }

  final DocStore store;

  /// Media bytes by resource identifier, stored as `Data/<identifier>`.
  /// Includes entries no resource references. Unmodifiable.
  final Map<String, Uint8List> media;

  /// The format version the document was read from ([FormatVersion.current]
  /// for a new document). Encoding always writes [FormatVersion.current].
  final FormatVersion version;

  /// Package entries outside the known layout (such as `Fonts/...`), by ZIP
  /// entry name, written back unchanged. A name ending in `/` is a
  /// directory entry, with empty bytes. Unmodifiable.
  final Map<String, Uint8List> extraEntries;
}

bool _isReserved(String name) =>
    name == _manifestName ||
    name == _mainName ||
    name == _opsName ||
    (name.startsWith(_dataPrefix) && !name.endsWith('/'));

final _drivePrefix = RegExp(r'^[A-Za-z]:');

/// Why [name] is not a safe relative entry name, or null if it is.
String? _unsafeReason(String name) {
  if (name.contains(r'\')) return 'contains a backslash';
  if (name.startsWith('/')) return 'is an absolute path';
  if (_drivePrefix.hasMatch(name)) return 'has a drive prefix';
  if (name.split('/').contains('..')) return 'has a ".." segment';
  return null;
}

/// Encodes [doc] as a `.mynote` ZIP.
Uint8List encodeMynote(MynoteDocument doc) {
  final archive = Archive();
  void add(
    String name,
    List<int> bytes, {
    CompressionType compression = CompressionType.deflate,
  }) {
    archive.addFile(ArchiveFile.bytes(name, bytes)..compression = compression);
  }

  add(
    _manifestName,
    utf8.encode(
      jsonEncode({
        'format': _formatId,
        'format_version': '${FormatVersion.current}',
        'generator': 'Mynote $kMynoteCoreVersion',
      }),
    ),
  );
  add(
    _mainName,
    utf8.encode(
      jsonEncode(presentationToSnapshot(projectPresentation(doc.store))),
    ),
  );
  final ops = StringBuffer();
  for (final op in doc.store.log) {
    ops
      ..write(jsonEncode(op.toJson()))
      ..write('\n');
  }
  add(_opsName, utf8.encode(ops.toString()));
  for (final MapEntry(:key, :value) in doc.media.entries) {
    // Media is usually compressed already; store it as it is.
    add('$_dataPrefix$key', value, compression: CompressionType.none);
  }
  for (final MapEntry(:key, :value) in doc.extraEntries.entries) {
    if (key.endsWith('/')) {
      archive.addFile(ArchiveFile.directory(key));
    } else {
      add(key, value);
    }
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Decodes a `.mynote` ZIP.
///
/// `main.json` must be a JSON object. If `history/ops.jsonl` is present it
/// is replayed into a fresh store and `main.json` is otherwise ignored. Otherwise the
/// store is seeded from `main.json` with ops stamped by [importActor].
///
/// Before any entry is decompressed, each entry's declared uncompressed
/// size is checked against [maxEntrySize] and their sum against
/// [maxTotalSize] (defaults [kMaxMynoteEntrySize] and
/// [kMaxMynoteTotalSize]); the ZIP reader never inflates an entry past its
/// declared size.
///
/// Throws [MynoteFormatException] for a bad ZIP, an entry or a total over
/// the size limits, a missing or invalid `manifest.json` or `main.json`, or
/// a malformed op; throws
/// [UnsupportedFormatVersion] for a major version above
/// [FormatVersion.current]. Never touches the file system.
MynoteDocument decodeMynote(
  Uint8List bytes, {
  required ActorId importActor,
  int maxEntrySize = kMaxMynoteEntrySize,
  int maxTotalSize = kMaxMynoteTotalSize,
}) {
  final entries = _readZip(bytes, maxEntrySize, maxTotalSize);

  final version = _readManifest(entries.remove(_manifestName));
  final main = entries.remove(_mainName);
  if (main == null) throw const MynoteFormatException('Missing main.json');
  final snapshot = _readJson(main, _mainName);
  if (snapshot is! Map<String, Object?>) {
    throw const MynoteFormatException('main.json is not an object');
  }
  final opsBytes = entries.remove(_opsName);
  // A history with no ops counts as none, so it cannot blank the document.
  final ops = opsBytes == null ? const <Op>[] : _readOps(opsBytes);

  final store = DocStore();
  if (ops.isNotEmpty) {
    store.applyAll(ops);
  } else {
    final presentation = presentationFromSnapshot(snapshot);
    try {
      DocumentEditor(
        store,
        LamportClock(importActor),
      ).transact('Import', (tx) => seedPresentation(tx, presentation));
    } catch (e) {
      // For example two objects sharing an id.
      throw MynoteFormatException('main.json cannot be imported: $e');
    }
  }

  final media = <String, Uint8List>{};
  final extra = <String, Uint8List>{};
  for (final MapEntry(:key, :value) in entries.entries) {
    // Directory entries, `Data/` included, are extra entries.
    final id = key.startsWith(_dataPrefix) && !key.endsWith('/')
        ? key.substring(_dataPrefix.length)
        : null;
    if (_unsafeReason(id ?? key) case final reason?) {
      throw MynoteFormatException('Unsafe entry name "$key": $reason');
    }
    if (id != null) {
      media[id] = value;
    } else {
      extra[key] = value;
    }
  }
  return MynoteDocument(
    store: store,
    media: media,
    version: version,
    extraEntries: extra,
  );
}

/// Every entry of the ZIP, by name; directory entries have empty bytes.
///
/// Checks the declared sizes against the limits before reading any content.
Map<String, Uint8List> _readZip(
  Uint8List bytes,
  int maxEntrySize,
  int maxTotalSize,
) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (e) {
    throw MynoteFormatException('Not a readable ZIP: $e');
  }
  var total = 0;
  for (final f in archive) {
    if (!f.isFile) continue;
    if (f.size < 0 || f.size > maxEntrySize) {
      throw MynoteFormatException(
        'Entry "${f.name}" declares ${f.size} bytes, '
        'over the limit of $maxEntrySize',
      );
    }
    total += f.size;
    if (total > maxTotalSize) {
      throw MynoteFormatException(
        'Entries declare more than the total limit of $maxTotalSize bytes',
      );
    }
  }
  try {
    return {
      for (final f in archive)
        f.name: f.isFile ? Uint8List.fromList(f.content) : Uint8List(0),
    };
  } catch (e) {
    throw MynoteFormatException('Not a readable ZIP: $e');
  }
}

FormatVersion _readManifest(Uint8List? bytes) {
  if (bytes == null) {
    throw const MynoteFormatException('Missing manifest.json');
  }
  final json = _readJson(bytes, _manifestName);
  if (json is! Map<String, Object?> || json['format'] != _formatId) {
    throw const MynoteFormatException('manifest.json is not a Mynote manifest');
  }
  final raw = json['format_version'];
  final FormatVersion version;
  try {
    version = FormatVersion.parse(raw as String);
  } catch (_) {
    throw MynoteFormatException('Bad format_version: $raw');
  }
  if (version.major > FormatVersion.current.major) {
    throw UnsupportedFormatVersion(version);
  }
  if (version.major < FormatVersion.current.major) {
    throw MynoteFormatException('Bad format_version: $raw');
  }
  return version;
}

Object? _readJson(Uint8List bytes, String name) {
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException catch (e) {
    throw MynoteFormatException('$name is not valid JSON: ${e.message}');
  }
}

List<Op> _readOps(Uint8List bytes) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException catch (e) {
    throw MynoteFormatException('$_opsName is not UTF-8: ${e.message}');
  }
  final ops = <Op>[];
  var lineNo = 0;
  for (final line in const LineSplitter().convert(text)) {
    lineNo++;
    if (line.trim().isEmpty) continue;
    try {
      final json = jsonDecode(line);
      if (json is! Map<String, Object?>) {
        throw const FormatException('not an object');
      }
      ops.add(Op.fromJson(json));
    } catch (e) {
      throw MynoteFormatException('$_opsName line $lineNo: $e');
    }
  }
  return ops;
}
