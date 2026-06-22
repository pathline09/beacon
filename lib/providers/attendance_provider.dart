import 'package:flutter/material.dart';
import '../models/attendance.dart';
import '../services/attendance_service.dart';

class AttendanceProvider extends ChangeNotifier {
  final AttendanceService _attendanceService = AttendanceService();

  List<AttendanceProject> _projects = [];
  AttendanceProject? _activeProject;
  List<AttendanceRecord> _todayRecords = [];
  bool _isLoading = false;
  String? _errorMessage;

  List<AttendanceProject> get projects => _projects;
  AttendanceProject? get activeProject => _activeProject;
  List<AttendanceRecord> get todayRecords => _todayRecords;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// 加载所有项目
  Future<void> loadProjects() async {
    _isLoading = true;
    notifyListeners();

    _projects = await _attendanceService.getAllProjects();
    _activeProject = await _attendanceService.getActiveProject();

    _isLoading = false;
    notifyListeners();
  }

  /// 创建考勤项目
  Future<bool> createProject(AttendanceProject project) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final id = await _attendanceService.createProject(project);
      await loadProjects();
      _isLoading = false;
      notifyListeners();
      return id > 0;
    } catch (e) {
      _errorMessage = '创建项目失败: $e';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// 删除考勤项目
  Future<bool> deleteProject(int projectId) async {
    final success = await _attendanceService.deleteProject(projectId);
    if (success) {
      await loadProjects();
    }
    return success;
  }

  /// 设置活跃项目
  Future<bool> setActiveProject(int projectId) async {
    final success = await _attendanceService.setActiveProject(projectId);
    if (success) {
      await loadProjects();
    }
    return success;
  }

  /// 加载今日签到记录
  Future<void> loadTodayRecords() async {
    if (_activeProject == null) return;
    _todayRecords =
        await _attendanceService.getTodayRecords(_activeProject!.id!);
    notifyListeners();
  }

  /// 检查今日是否已签到
  Future<bool> hasCheckedInToday(String personIdNumber) async {
    if (_activeProject == null) return false;
    return await _attendanceService.hasCheckedInToday(
        _activeProject!.id!, personIdNumber);
  }

  /// 添加签到记录（离线模式）
  Future<int> addRecord(AttendanceRecord record) async {
    final id = await _attendanceService.addRecord(record);
    await loadTodayRecords();
    return id;
  }

  /// 获取项目记录
  Future<List<AttendanceRecord>> getProjectRecords(int projectId) async {
    return await _attendanceService.getProjectRecords(projectId);
  }

  /// 获取未同步记录
  Future<List<AttendanceRecord>> getUnsyncedRecords() async {
    return await _attendanceService.getUnsyncedRecords();
  }

  /// 标记同步
  Future<bool> markAsSynced(int recordId) async {
    return await _attendanceService.markAsSynced(recordId);
  }

  /// 导出记录
  Future<List<Map<String, dynamic>>> exportRecords(int projectId) async {
    return await _attendanceService.exportRecords(projectId);
  }

  /// 获取日统计
  Future<List<Map<String, dynamic>>> getDailyStats(int projectId) async {
    return await _attendanceService.getDailyStats(projectId);
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
