import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../models/person.dart';
import 'database_helper.dart';

class PersonService {
  static final PersonService _instance = PersonService._internal();
  factory PersonService() => _instance;
  PersonService._internal();

  final DatabaseHelper _db = DatabaseHelper();

  /// 获取所有人员
  Future<List<Person>> getAllPersons() async {
    final db = await _db.database;
    final result = await db.query('persons', orderBy: 'name ASC');
    return result.map((m) => Person.fromMap(m)).toList();
  }

  /// 根据编号获取人员
  Future<Person?> getPersonByIdNumber(String idNumber) async {
    final db = await _db.database;
    final result = await db.query(
      'persons',
      where: 'id_number = ?',
      whereArgs: [idNumber],
    );
    if (result.isEmpty) return null;
    return Person.fromMap(result.first);
  }

  /// 根据ID获取人员
  Future<Person?> getPersonById(int id) async {
    final db = await _db.database;
    final result = await db.query(
      'persons',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isEmpty) return null;
    return Person.fromMap(result.first);
  }

  /// 搜索人员（按姓名或编号）
  Future<List<Person>> searchPersons(String query) async {
    final db = await _db.database;
    final result = await db.query(
      'persons',
      where: 'name LIKE ? OR id_number LIKE ?',
      whereArgs: ['%$query%', '%$query%'],
      orderBy: 'name ASC',
    );
    return result.map((m) => Person.fromMap(m)).toList();
  }

  /// 获取未采集人脸的人员
  Future<List<Person>> getPersonsWithoutFace() async {
    final db = await _db.database;
    final result = await db.query(
      'persons',
      where: 'face_image_path IS NULL OR face_image_path = ?',
      whereArgs: [''],
      orderBy: 'name ASC',
    );
    return result.map((m) => Person.fromMap(m)).toList();
  }

  /// 从 JSON 文件批量导入人员
  /// JSON 格式: [{"name": "张三", "id_number": "110101..."}, ...]
  Future<(int, List<String>)> importFromJson(String filePath) async {
    final errors = <String>[];
    var count = 0;

    try {
      final content = await File(filePath).readAsString(encoding: utf8);
      final parsed = _parseJsonPersons(content, errors);
      for (final p in parsed) {
        if (await _upsertPerson(p.name, p.idNumber)) {
          count++;
        } else {
          errors.add('${p.name}(${p.idNumber}): 导入失败');
        }
      }
    } catch (e) {
      errors.add('文件解析失败: $e');
    }

    return (count, errors);
  }

  /// 从 JSON 字符串（而非文件）导入，供模板粘贴用
  Future<(int, List<String>)> importFromJsonString(String jsonString) async {
    final errors = <String>[];
    var count = 0;

    try {
      final parsed = _parseJsonPersons(jsonString, errors);
      for (final p in parsed) {
        if (await _upsertPerson(p.name, p.idNumber)) {
          count++;
        } else {
          errors.add('${p.name}(${p.idNumber}): 导入失败');
        }
      }
    } catch (e) {
      errors.add('数据解析失败: $e');
    }

    return (count, errors);
  }

  List<({String name, String idNumber})> _parseJsonPersons(
      String content, List<String> errors) {
    final result = <({String name, String idNumber})>[];
    final list = jsonDecode(content) as List;
    for (final item in list) {
      final name = (item['name'] ?? '').toString().trim();
      final idNumber = (item['id_number'] ?? '').toString().trim();
      if (name.isEmpty || idNumber.isEmpty) {
        errors.add('跳过无效条目: name=$name, id_number=$idNumber');
        continue;
      }
      if (idNumber.isEmpty) {
        errors.add('$name: 编号不能为空');
        continue;
      }
      result.add((name: name, idNumber: idNumber));
    }
    return result;
  }

  /// 读取内置 JSON 模板
  Future<String> loadTemplateJson() async {
    return await rootBundle.loadString('assets/person_template.json');
  }

  /// 手动添加单条人员记录
  Future<String?> addPerson(String name, String idNumber) async {
    if (name.trim().isEmpty) return '姓名不能为空';
    if (idNumber.trim().isEmpty) return '编号不能为空';

    if (await _upsertPerson(name.trim(), idNumber.trim())) {
      return null; // success
    }
    return '添加失败，编号可能已存在';
  }
  /// 必填列: 姓名(name), 编号(id_number)
  /// 返回 (成功导入数量, 错误信息列表)
  Future<(int, List<String>)> importFromExcel(String filePath) async {
    final errors = <String>[];
    var count = 0;

    try {
      final fileBytes = await File(filePath).readAsBytes();
      final excel = Excel.decodeBytes(fileBytes);
      final sheet = excel.tables.keys.first;
      final rows = excel.tables[sheet]?.rows ?? [];

      if (rows.isEmpty) {
        errors.add('Excel 文件为空');
        return (0, errors);
      }

      // 解析表头（跳过空行）
      final headers = <String, int>{};
      final headerRow = rows.first;
      for (var i = 0; i < headerRow.length; i++) {
        final h = (headerRow[i]?.value?.toString() ?? '').trim();
        if (h.isNotEmpty) headers[h] = i;
      }

      // 检查必填列
      int? nameCol = headers['姓名'] ?? headers['name'] ?? headers['NAME'];
      int? idCol = headers['编号'] ??
          headers['id_number'] ??
          headers['ID'] ??
          headers['身份证号码'] ??
          headers['身份证号'];

      if (nameCol == null || idCol == null) {
        errors.add('Excel 表头缺少必填列: 姓名、编号。'
            '当前表头: ${headers.keys.join(', ')}');
        return (0, errors);
      }

      for (var r = 1; r < rows.length; r++) {
        final cells = rows[r];
        if (cells.length <= nameCol || cells.length <= idCol) continue;

        final name = (cells[nameCol]?.value?.toString() ?? '').trim();
        final idNumber = (cells[idCol]?.value?.toString() ?? '').trim();

        if (name.isEmpty || idNumber.isEmpty) continue;

        // 校验编号不为空
        if (idNumber.isEmpty) {
          errors.add('$name: 编号不能为空');
          continue;
        }

        if (await _upsertPerson(name, idNumber)) {
          count++;
        } else {
          errors.add('$name($idNumber): 导入失败');
        }
      }
    } catch (e) {
      errors.add('文件解析失败: $e');
    }

    return (count, errors);
  }

  /// 从 CSV 文件批量导入人员
  /// 返回 (成功导入数量, 错误信息列表)
  Future<(int, List<String>)> importFromCsv(String filePath) async {
    final errors = <String>[];
    var count = 0;

    try {
      final content = await File(filePath).readAsString(encoding: utf8);
      final rows = const CsvToListConverter(eol: '\n').convert(content);

      if (rows.isEmpty) {
        errors.add('CSV 文件为空');
        return (0, errors);
      }

      // 解析表头
      final headerRow = rows.first.map((e) => e.toString().trim()).toList();
      final nameCol = headerRow.indexWhere(
          (h) => h == '姓名' || h == 'name' || h == 'NAME');
      final idCol = headerRow.indexWhere((h) =>
          h == '编号' || h == 'id_number' || h == 'ID' || h == '身份证号码' || h == '身份证号');

      if (nameCol == -1 || idCol == -1) {
        errors.add('CSV 表头缺少必填列: 姓名、编号。'
            '当前表头: ${headerRow.join(', ')}');
        return (0, errors);
      }

      for (var r = 1; r < rows.length; r++) {
        final cells = rows[r];
        if (cells.length <= nameCol || cells.length <= idCol) continue;

        final name = (cells[nameCol].toString()).trim();
        final idNumber = (cells[idCol].toString()).trim();

        if (name.isEmpty || idNumber.isEmpty) continue;

        if (idNumber.isEmpty) {
          errors.add('$name: 编号不能为空');
          continue;
        }

        if (await _upsertPerson(name, idNumber)) {
          count++;
        } else {
          errors.add('$name($idNumber): 导入失败');
        }
      }
    } catch (e) {
      errors.add('文件解析失败: $e');
    }

    return (count, errors);
  }

  /// 插入或更新人员（以编号去重）
  Future<bool> _upsertPerson(String name, String idNumber) async {
    try {
      final db = await _db.database;
      final existing = await db.query(
        'persons',
        where: 'id_number = ?',
        whereArgs: [idNumber],
      );

      if (existing.isNotEmpty) {
        // 已存在，更新姓名
        await db.update(
          'persons',
          {
            'name': name,
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id_number = ?',
          whereArgs: [idNumber],
        );
      } else {
        // 新增
        await db.insert('persons', {
          'name': name,
          'id_number': idNumber,
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 删除人员及其关联的人脸特征
  Future<bool> deletePerson(String idNumber) async {
    try {
      final db = await _db.database;
      // 先删除人脸特征
      await db.delete('face_features',
          where: 'person_id_number = ?', whereArgs: [idNumber]);
      // 再删除人员
      await db.delete('persons',
          where: 'id_number = ?', whereArgs: [idNumber]);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 更新人员人脸信息
  Future<bool> updateFaceInfo(String idNumber, String? faceImagePath) async {
    try {
      final db = await _db.database;
      await db.update(
        'persons',
        {
          'face_image_path': faceImagePath ?? '',
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id_number = ?',
        whereArgs: [idNumber],
      );
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 更新人员人脸特征数量
  Future<bool> updateFaceFeatureCount(String idNumber, int count) async {
    try {
      final db = await _db.database;
      await db.update(
        'persons',
        {
          'face_feature_count': count,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id_number = ?',
        whereArgs: [idNumber],
      );
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 获取人员总数（含未采集照片数）
  Future<Map<String, int>> getStatistics() async {
    final db = await _db.database;
    final total = _firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM persons')) ??
        0;
    final noFace = _firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM persons WHERE face_image_path IS NULL OR face_image_path = ""')) ??
        0;
    return {'total': total, 'noFace': noFace};
  }

  int? _firstIntValue(List<Map<String, Object?>> list) {
    if (list.isEmpty) return null;
    return list.first.values.first as int?;
  }

  /// 批量删除所有人员
  Future<void> deleteAllPersons() async {
    final db = await _db.database;
    await db.delete('face_features');
    await db.delete('persons');
  }
}
