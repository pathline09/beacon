import '../models/attendance.dart';
import 'database_helper.dart';

class AttendanceService {
  static final AttendanceService _instance = AttendanceService._internal();
  factory AttendanceService() => _instance;
  AttendanceService._internal();

  final DatabaseHelper _db = DatabaseHelper();

  // ========== 考勤项目管理 ==========

  /// 创建考勤项目
  Future<int> createProject(AttendanceProject project) async {
    final db = await _db.database;
    final id = await db.insert('attendance_projects', project.toMap());
    return id;
  }

  /// 更新考勤项目
  Future<bool> updateProject(AttendanceProject project) async {
    if (project.id == null) return false;
    final db = await _db.database;
    final count = await db.update(
      'attendance_projects',
      project.toMap(),
      where: 'id = ?',
      whereArgs: [project.id],
    );
    return count > 0;
  }

  /// 删除考勤项目及其所有记录
  Future<bool> deleteProject(int projectId) async {
    final db = await _db.database;
    // 删除关联的考勤记录
    await db.delete('attendance_records',
        where: 'project_id = ?', whereArgs: [projectId]);
    // 删除项目
    final count = await db.delete('attendance_projects',
        where: 'id = ?', whereArgs: [projectId]);
    return count > 0;
  }

  /// 获取所有考勤项目
  Future<List<AttendanceProject>> getAllProjects() async {
    final db = await _db.database;
    final result =
        await db.query('attendance_projects', orderBy: 'created_at DESC');
    return result.map((m) => AttendanceProject.fromMap(m)).toList();
  }

  /// 获取单个考勤项目
  Future<AttendanceProject?> getProject(int projectId) async {
    final db = await _db.database;
    final result = await db.query(
      'attendance_projects',
      where: 'id = ?',
      whereArgs: [projectId],
    );
    if (result.isEmpty) return null;
    return AttendanceProject.fromMap(result.first);
  }

  /// 获取当前活跃的考勤项目
  Future<AttendanceProject?> getActiveProject() async {
    final db = await _db.database;
    final result = await db.query(
      'attendance_projects',
      where: 'is_active = ?',
      whereArgs: [1],
    );
    if (result.isEmpty) return null;
    return AttendanceProject.fromMap(result.first);
  }

  /// 设置活跃项目（先取消所有，再设置指定项目）
  Future<bool> setActiveProject(int projectId) async {
    final db = await _db.database;
    await db.update('attendance_projects', {'is_active': 0});
    final count = await db.update(
      'attendance_projects',
      {'is_active': 1},
      where: 'id = ?',
      whereArgs: [projectId],
    );
    return count > 0;
  }

  // ========== 考勤记录管理 ==========

  /// 添加考勤记录
  Future<int> addRecord(AttendanceRecord record) async {
    final db = await _db.database;
    final id = await db.insert('attendance_records', record.toMap());
    return id;
  }

  /// 检查同一人当天是否已在指定项目中签到
  Future<bool> hasCheckedInToday(int projectId, String personIdNumber) async {
    final db = await _db.database;
    final now = DateTime.now();
    final todayStart =
        DateTime(now.year, now.month, now.day).toIso8601String();
    final tomorrowStart =
        DateTime(now.year, now.month, now.day + 1).toIso8601String();

    final result = await db.query(
      'attendance_records',
      where: 'project_id = ? AND person_id_number = ? '
          'AND checkin_time >= ? AND checkin_time < ?',
      whereArgs: [projectId, personIdNumber, todayStart, tomorrowStart],
    );
    return result.isNotEmpty;
  }

  /// 获取今日签到记录（指定项目）
  Future<List<AttendanceRecord>> getTodayRecords(int projectId) async {
    final db = await _db.database;
    final now = DateTime.now();
    final todayStart =
        DateTime(now.year, now.month, now.day).toIso8601String();
    final tomorrowStart =
        DateTime(now.year, now.month, now.day + 1).toIso8601String();

    final result = await db.query(
      'attendance_records',
      where: 'project_id = ? AND checkin_time >= ? AND checkin_time < ?',
      whereArgs: [projectId, todayStart, tomorrowStart],
      orderBy: 'checkin_time DESC',
    );
    return result.map((m) => AttendanceRecord.fromMap(m)).toList();
  }

  /// 获取指定项目的所有考勤记录
  Future<List<AttendanceRecord>> getProjectRecords(int projectId) async {
    final db = await _db.database;
    final result = await db.query(
      'attendance_records',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'checkin_time DESC',
    );
    return result.map((m) => AttendanceRecord.fromMap(m)).toList();
  }

  /// 按日期范围查询考勤记录
  Future<List<AttendanceRecord>> getRecordsByDateRange(
      int projectId, DateTime start, DateTime end) async {
    final db = await _db.database;
    final result = await db.query(
      'attendance_records',
      where: 'project_id = ? AND checkin_time >= ? AND checkin_time <= ?',
      whereArgs: [
        projectId,
        start.toIso8601String(),
        end.toIso8601String(),
      ],
      orderBy: 'checkin_time DESC',
    );
    return result.map((m) => AttendanceRecord.fromMap(m)).toList();
  }

  /// 获取所有未同步的记录（离线模式后续同步用）
  Future<List<AttendanceRecord>> getUnsyncedRecords() async {
    final db = await _db.database;
    final result = await db.query(
      'attendance_records',
      where: 'synced = ? AND mode = ?',
      whereArgs: [0, 0], // 未同步的离线记录
    );
    return result.map((m) => AttendanceRecord.fromMap(m)).toList();
  }

  /// 标记记录为已同步
  Future<bool> markAsSynced(int recordId) async {
    final db = await _db.database;
    final count = await db.update(
      'attendance_records',
      {'synced': 1},
      where: 'id = ?',
      whereArgs: [recordId],
    );
    return count > 0;
  }

  /// 删除考勤记录
  Future<bool> deleteRecord(int recordId) async {
    final db = await _db.database;
    final count = await db.delete('attendance_records',
        where: 'id = ?', whereArgs: [recordId]);
    return count > 0;
  }

  /// 获取考勤统计（按日期分组统计签到人数）
  Future<List<Map<String, dynamic>>> getDailyStats(int projectId) async {
    final db = await _db.database;
    final result = await db.rawQuery('''
      SELECT DATE(checkin_time) as date, COUNT(*) as count
      FROM attendance_records
      WHERE project_id = ?
      GROUP BY DATE(checkin_time)
      ORDER BY date DESC
    ''', [projectId]);
    return result;
  }

  /// 获取导出数据（按项目，全量记录）
  Future<List<Map<String, dynamic>>> exportRecords(int projectId) async {
    final db = await _db.database;
    return await db.rawQuery('''
      SELECT person_name as '姓名', person_id_number as '编号',
             checkin_time as '签到时间'
      FROM attendance_records
      WHERE project_id = ?
      ORDER BY checkin_time DESC
    ''', [projectId]);
  }

  /// 获取项目参与人员（已签到过的人员列表）
  Future<List<Map<String, dynamic>>> getCheckedInPersons(int projectId) async {
    final db = await _db.database;
    return await db.rawQuery('''
      SELECT DISTINCT person_name, person_id_number
      FROM attendance_records
      WHERE project_id = ?
      ORDER BY person_name ASC
    ''', [projectId]);
  }
}
