import 'package:flutter/material.dart';
import '../models/person.dart';
import '../services/person_service.dart';

class PersonProvider extends ChangeNotifier {
  final PersonService _personService = PersonService();

  List<Person> _persons = [];
  List<Person> _filteredPersons = [];
  bool _isLoading = false;
  String? _errorMessage;
  String _searchQuery = '';

  List<Person> get persons => _searchQuery.isEmpty ? _persons : _filteredPersons;
  List<Person> get allPersons => _persons;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// 加载所有人员
  Future<void> loadPersons() async {
    _isLoading = true;
    notifyListeners();

    _persons = await _personService.getAllPersons();
    _applyFilter();

    _isLoading = false;
    notifyListeners();
  }

  /// 搜索人员
  void search(String query) {
    _searchQuery = query;
    _applyFilter();
    notifyListeners();
  }

  void _applyFilter() {
    if (_searchQuery.isEmpty) {
      _filteredPersons = _persons;
    } else {
      final q = _searchQuery.toLowerCase();
      _filteredPersons = _persons.where((p) {
        return p.name.toLowerCase().contains(q) ||
            p.idNumber.contains(q);
      }).toList();
    }
  }

  /// 从 JSON 导入
  Future<ImportResult> importFromJson(String filePath) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final (count, errors) = await _personService.importFromJson(filePath);
    await loadPersons();

    _isLoading = false;
    notifyListeners();

    return ImportResult(
      success: errors.isEmpty,
      importedCount: count,
      errors: errors,
    );
  }

  /// 从 JSON 字符串导入（粘贴）
  Future<ImportResult> importFromJsonString(String jsonString) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final (count, errors) = await _personService.importFromJsonString(jsonString);
    await loadPersons();

    _isLoading = false;
    notifyListeners();

    return ImportResult(
      success: errors.isEmpty,
      importedCount: count,
      errors: errors,
    );
  }

  /// 手动添加单条
  Future<String?> addPerson(String name, String idNumber) async {
    final error = await _personService.addPerson(name, idNumber);
    if (error == null) {
      await loadPersons();
    }
    return error;
  }
  Future<ImportResult> importFromExcel(String filePath) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final (count, errors) = await _personService.importFromExcel(filePath);
    await loadPersons();

    _isLoading = false;
    notifyListeners();

    return ImportResult(
      success: errors.isEmpty,
      importedCount: count,
      errors: errors,
    );
  }

  /// 从 CSV 导入
  Future<ImportResult> importFromCsv(String filePath) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final (count, errors) = await _personService.importFromCsv(filePath);
    await loadPersons();

    _isLoading = false;
    notifyListeners();

    return ImportResult(
      success: errors.isEmpty,
      importedCount: count,
      errors: errors,
    );
  }

  /// 删除人员
  Future<bool> deletePerson(String idNumber) async {
    final success = await _personService.deletePerson(idNumber);
    if (success) {
      await loadPersons();
    }
    return success;
  }

  /// 获取统计
  Future<Map<String, int>> getStatistics() async {
    return await _personService.getStatistics();
  }

  /// 更新人脸信息
  Future<bool> updateFaceInfo(String idNumber, String? path) async {
    final success = await _personService.updateFaceInfo(idNumber, path);
    if (success) {
      await loadPersons();
    }
    return success;
  }

  /// 读取内置 JSON 模板
  Future<String> loadTemplateJson() async {
    return _personService.loadTemplateJson();
  }
  Future<Person?> getPersonByIdNumber(String idNumber) async {
    return await _personService.getPersonByIdNumber(idNumber);
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}

class ImportResult {
  final bool success;
  final int importedCount;
  final List<String> errors;

  ImportResult({
    required this.success,
    required this.importedCount,
    required this.errors,
  });
}
