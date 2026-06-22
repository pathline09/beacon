// 数据库表结构常量
class TableNames {
  static const String admins = 'admins';
  static const String persons = 'persons';
  static const String projects = 'attendance_projects';
  static const String records = 'attendance_records';
  static const String faceFeatures = 'face_features';
}

// 考勤模式枚举
enum AttendanceMode { offline, online }

// 系统默认配置
class AppConfig {
  // 默认管理员账号
  static const String defaultAdminUsername = 'admin';
  static const String defaultAdminPassword = 'admin123';

  // 人脸识别余弦相似度阈值（face_detection_tflite: -1.0 到 1.0, 越高越像）
  // > 0.6 = 极可能是同一人, > 0.5 = 大概率同一人, < 0.3 = 不同人
  static const double faceMatchThreshold = 0.55;

  // 数据库名
  static const String dbName = 'face_checkin.db';
  static const int dbVersion = 1;

  // 防重复签到: 同一天同一项目同一人只能签到一次
  static bool isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

// 局域网服务器配置
class ServerConfig {
  static const String defaultPort = '8080';
  static const String apiLogin = '/api/auth/login';
  static const String apiPersons = '/api/persons';
  static const String apiFaces = '/api/faces';
  static const String apiCheckin = '/api/attendance/checkin';
  static const String apiRecords = '/api/attendance/records';
  static const String apiSync = '/api/sync';
}
