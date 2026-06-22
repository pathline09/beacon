import 'dart:typed_data';
import 'package:face_detection_tflite/face_detection_tflite.dart';
import 'database_helper.dart';

class FaceFeatureService {
  static final FaceFeatureService _instance = FaceFeatureService._internal();
  factory FaceFeatureService() => _instance;
  FaceFeatureService._internal();

  final DatabaseHelper _db = DatabaseHelper();

  /// 保存人脸嵌入向量
  Future<int> saveEmbedding(String personIdNumber, Float32List embedding) async {
    final db = await _db.database;
    return await db.insert('face_features', {
      'person_id_number': personIdNumber,
      'features': _embeddingToBlob(embedding),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// 获取某个人员的所有嵌入向量
  Future<List<StoredEmbedding>> getEmbeddingsByPerson(String idNumber) async {
    final db = await _db.database;
    final result = await db.query(
      'face_features',
      where: 'person_id_number = ?',
      whereArgs: [idNumber],
    );
    return result.map((m) => StoredEmbedding(
      personIdNumber: m['person_id_number'] as String,
      embedding: _embeddingFromBlob(m['features'] as String),
      id: m['id'] as int,
    )).toList();
  }

  /// 获取所有嵌入向量（用于 1:N 比对）
  Future<List<StoredEmbedding>> getAllEmbeddings() async {
    final db = await _db.database;
    final result = await db.query('face_features');
    return result.map((m) => StoredEmbedding(
      personIdNumber: m['person_id_number'] as String,
      embedding: _embeddingFromBlob(m['features'] as String),
      id: m['id'] as int,
    )).toList();
  }

  /// 删除指定人员的所有嵌入
  Future<bool> deleteEmbeddingsByPerson(String idNumber) async {
    final db = await _db.database;
    final count = await db.delete(
      'face_features',
      where: 'person_id_number = ?',
      whereArgs: [idNumber],
    );
    return count >= 0;
  }

  /// 替换指定人员的嵌入向量（先删后增）
  Future<bool> replaceEmbedding(String idNumber, Float32List embedding) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('face_features',
          where: 'person_id_number = ?', whereArgs: [idNumber]);
      await txn.insert('face_features', {
        'person_id_number': idNumber,
        'features': _embeddingToBlob(embedding),
        'created_at': DateTime.now().toIso8601String(),
      });
    });
    return true;
  }

  /// 1:N 人脸比对（基于余弦相似度）
  /// 返回 [personIdNumber, similarity] 列表，按相似度降序排列
  Future<List<({String idNumber, double similarity})>> matchFace(
      Float32List queryEmbedding, double threshold) async {
    final allEmbeddings = await getAllEmbeddings();
    final results = <({String idNumber, double similarity})>[];

    for (final stored in allEmbeddings) {
      final similarity = FaceDetector.compareFaces(queryEmbedding, stored.embedding);
      if (similarity >= threshold) {
        results.add((idNumber: stored.personIdNumber, similarity: similarity));
      }
    }

    // 按相似度降序
    results.sort((a, b) => b.similarity.compareTo(a.similarity));
    return results;
  }

  /// 获取嵌入总数
  Future<int> getEmbeddingCount() async {
    final db = await _db.database;
    final result = await db.rawQuery('SELECT COUNT(*) FROM face_features');
    return (result.first.values.first as int?) ?? 0;
  }

  /// Float32List → Base64 字符串（数据库存储）
  String _embeddingToBlob(Float32List embedding) {
    return embedding.buffer.asUint8List().join(',');
  }

  /// Base64 字符串 → Float32List
  Float32List _embeddingFromBlob(String blob) {
    final bytes = blob.split(',').map((s) => int.parse(s.trim())).toList();
    final buffer = Uint8List.fromList(bytes).buffer;
    return Float32List.view(buffer, 0, bytes.length ~/ 4);
  }
}

/// 存储的嵌入向量
class StoredEmbedding {
  final int? id;
  final String personIdNumber;
  final Float32List embedding;

  StoredEmbedding({
    this.id,
    required this.personIdNumber,
    required this.embedding,
  });
}
