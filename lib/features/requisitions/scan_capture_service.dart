import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite/sqflite.dart';

import '../../models/firestore_enums.dart';
import '../../models/scan.dart';

class ReviewFormData {
  ReviewFormData({
    this.decision,
    this.name = '',
    this.remarks = '',
    required this.date,
    this.pages = const [],
  });
  final ReviewDecision? decision;
  final String name, remarks;
  final DateTime date;
  final List<Uint8List> pages;
  ReviewFormData withPages(List<Uint8List> value) => ReviewFormData(
    decision: decision,
    name: name,
    remarks: remarks,
    date: date,
    pages: value,
  );
}

/// Android may destroy the activity while its camera/gallery intent is open.
/// Stage that form (including earlier pages) in app-private cache. A recovered
/// result belongs to its original staff UID, requisition and revision.
class ScanCaptureService {
  ScanCaptureService({ImagePicker? picker}) : picker = picker ?? ImagePicker();
  final ImagePicker picker;
  Future<Database>? _database;
  Future<void>? _recovery;

  Future<Database> get _db => _database ??= _openDatabase();

  Future<Database> _openDatabase() async => openDatabase(
    '${await getDatabasesPath()}/review-picker.db',
    version: 1,
    onCreate: (db, _) async {
      await db.execute(
        'CREATE TABLE forms (origin TEXT PRIMARY KEY, decision TEXT, name TEXT, remarks TEXT, date INTEGER, pending INTEGER, replaceAt INTEGER, error TEXT)',
      );
      await db.execute(
        'CREATE TABLE pages (origin TEXT, position INTEGER, jpeg BLOB, PRIMARY KEY(origin,position))',
      );
    },
  );

  static Future<Uint8List> compressPage(String path) async {
    // The native Android codec applies EXIF orientation. A minHeight of one
    // makes displayed width the limiting dimension and preserves aspect ratio.
    for (final width in [1600, 1280, 960, 720]) {
      for (final quality in [85, 65, 45]) {
        final bytes = await FlutterImageCompress.compressWithFile(
          path,
          minWidth: width,
          minHeight: 1,
          quality: quality,
          keepExif: false,
        );
        if (bytes != null &&
            bytes.isNotEmpty &&
            bytes.length <= Scan.maxJpegBytes) {
          return bytes;
        }
      }
    }
    throw const FormatException(
      'This image could not be converted to a JPEG of 400 KB or less.',
    );
  }

  Future<void> _store(
    String origin,
    ReviewFormData data, {
    bool pending = false,
    int? replaceAt,
    String? error,
  }) async {
    final db = await _db;
    await db.transaction((txn) async {
      final batch = txn.batch();
      batch.insert('forms', {
        'origin': origin,
        'decision': data.decision?.name,
        'name': data.name,
        'remarks': data.remarks,
        'date': data.date.millisecondsSinceEpoch,
        'pending': pending ? 1 : 0,
        'replaceAt': replaceAt,
        'error': error,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      batch.delete('pages', where: 'origin = ?', whereArgs: [origin]);
      for (var i = 0; i < data.pages.length; i++) {
        batch.insert('pages', {
          'origin': origin,
          'position': i,
          'jpeg': data.pages[i],
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<ReviewFormData> _read(Map<String, Object?> row) async {
    final db = await _db;
    final rows = await db.query(
      'pages',
      columns: ['jpeg'],
      where: 'origin = ?',
      whereArgs: [row['origin']],
      orderBy: 'position',
    );
    return ReviewFormData(
      name: row['name'] as String,
      remarks: row['remarks'] as String,
      date: DateTime.fromMillisecondsSinceEpoch(row['date'] as int),
      decision: row['decision'] == null
          ? null
          : ReviewDecision.values.byName(row['decision'] as String),
      pages: [for (final page in rows) page['jpeg'] as Uint8List],
    );
  }

  Future<ReviewFormData> _attach(
    ReviewFormData draft,
    List<XFile> files,
    int? replaceAt,
  ) async {
    final pages = [...draft.pages];
    for (var i = 0; i < files.length; i++) {
      final jpeg = await compressPage(files[i].path);
      if (replaceAt != null) {
        pages[replaceAt] = jpeg;
        break;
      }
      pages.add(jpeg);
      // Stop a very large gallery selection before decoding the remaining files.
      final problem = Scan.payloadError(pages, draft.name, draft.remarks);
      if (problem != null) {
        throw FormatException(
          'The selection exceeds one batch at selected image ${i + 1}. Select fewer images. $problem',
        );
      }
    }
    return draft.withPages(pages);
  }

  Future<void> _recover() async {
    final db = await _db;
    final pending = await db.query('forms', where: 'pending = 1', limit: 1);
    if (pending.isEmpty) return;
    final row = pending.single;
    final origin = row['origin'] as String;
    final draft = await _read(row);
    try {
      final lost = await picker.retrieveLostData();
      if (lost.exception != null) throw lost.exception!;
      final recovered = await _attach(
        draft,
        lost.files ?? [if (lost.file != null) lost.file!],
        row['replaceAt'] as int?,
      );
      await _store(origin, recovered);
    } catch (_) {
      await _store(
        origin,
        draft,
        error:
            'The interrupted capture could not be restored. Retake that page.',
      );
    }
  }

  Future<({ReviewFormData? draft, String? error})> restore(
    String origin,
  ) async {
    await (_recovery ??= _recover());
    final db = await _db;
    final rows = await db.query(
      'forms',
      where: 'origin = ?',
      whereArgs: [origin],
      limit: 1,
    );
    if (rows.isEmpty) return (draft: null, error: null);
    return (
      draft: await _read(rows.single),
      error: rows.single['error'] as String?,
    );
  }

  Future<ReviewFormData> capture(
    String origin,
    ReviewFormData draft,
    ImageSource source, {
    int? replaceAt,
  }) async {
    await (_recovery ??= _recover());
    await _store(origin, draft, pending: true, replaceAt: replaceAt);
    try {
      final files = <XFile>[];
      if (source == ImageSource.gallery && replaceAt == null) {
        files.addAll(await picker.pickMultiImage());
      } else {
        final file = await picker.pickImage(source: source);
        if (file != null) files.add(file);
      }
      final result = await _attach(draft, files, replaceAt);
      await _store(origin, result);
      return result;
    } catch (_) {
      await _store(origin, draft);
      rethrow;
    }
  }

  Future<void> discard(String origin) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('pages', where: 'origin = ?', whereArgs: [origin]);
      await txn.delete('forms', where: 'origin = ?', whereArgs: [origin]);
    });
  }

  Future<void> clearLocalDrafts() async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('pages');
      await txn.delete('forms');
    });
    await db.close();
    _database = null;
  }

  Future<void> close() async {
    final open = _database;
    _database = null;
    if (open != null) await (await open).close();
  }
}
