import '../config/app_config.dart';

// 考勤项目模型
class AttendanceProject {
  final int? id;
  final String name;
  final AttendanceMode mode; // 离线 / 在线(局域网)
  final String? serverUrl; // 在线模式下的服务器地址
  final String description;
  final bool isActive; // 是否当前活跃项目
  final DateTime createdAt;

  AttendanceProject({
    this.id,
    required this.name,
    required this.mode,
    this.serverUrl,
    this.description = '',
    this.isActive = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'name': name,
        'mode': mode.index,
        'server_url': serverUrl,
        'description': description,
        'is_active': isActive ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
      };

  factory AttendanceProject.fromMap(Map<String, dynamic> map) =>
      AttendanceProject(
        id: map['id'] as int?,
        name: map['name'] as String,
        mode: AttendanceMode.values[map['mode'] as int],
        serverUrl: map['server_url'] as String?,
        description: (map['description'] as String?) ?? '',
        isActive: (map['is_active'] as int) == 1,
        createdAt: DateTime.parse(map['created_at'] as String),
      );

  AttendanceProject copyWith({
    int? id,
    String? name,
    AttendanceMode? mode,
    String? serverUrl,
    String? description,
    bool? isActive,
    DateTime? createdAt,
  }) =>
      AttendanceProject(
        id: id ?? this.id,
        name: name ?? this.name,
        mode: mode ?? this.mode,
        serverUrl: serverUrl ?? this.serverUrl,
        description: description ?? this.description,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt ?? this.createdAt,
      );
}

// 考勤记录模型
class AttendanceRecord {
  final int? id;
  final int projectId;
  final String personName;
  final String personIdNumber;
  final DateTime checkinTime;
  final AttendanceMode mode; // 记录考勤发生的模式
  final bool synced; // 是否已同步到服务器（离线模式后续同步用）

  AttendanceRecord({
    this.id,
    required this.projectId,
    required this.personName,
    required this.personIdNumber,
    required this.checkinTime,
    required this.mode,
    this.synced = false,
  });

  Map<String, dynamic> toMap() => {
        'project_id': projectId,
        'person_name': personName,
        'person_id_number': personIdNumber,
        'checkin_time': checkinTime.toIso8601String(),
        'mode': mode.index,
        'synced': synced ? 1 : 0,
      };

  factory AttendanceRecord.fromMap(Map<String, dynamic> map) =>
      AttendanceRecord(
        id: map['id'] as int?,
        projectId: map['project_id'] as int,
        personName: map['person_name'] as String,
        personIdNumber: map['person_id_number'] as String,
        checkinTime: DateTime.parse(map['checkin_time'] as String),
        mode: AttendanceMode.values[map['mode'] as int],
        synced: (map['synced'] as int?) == 1,
      );
}
