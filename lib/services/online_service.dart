import 'package:dio/dio.dart';
import '../config/app_config.dart';
import '../models/attendance.dart';
import '../models/person.dart';

/// 在线（局域网）模式下的服务器通信服务
class OnlineService {
  static final OnlineService _instance = OnlineService._internal();
  factory OnlineService() => _instance;
  OnlineService._internal();

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 10),
  ));

  String? _baseUrl;
  String? _token;

  void configure(String serverUrl, {String? token}) {
    _baseUrl = serverUrl.endsWith('/')
        ? serverUrl.substring(0, serverUrl.length - 1)
        : serverUrl;
    _token = token;
  }

  String get baseUrl => _baseUrl ?? '';
  bool get isConfigured => _baseUrl != null && _baseUrl!.isNotEmpty;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  /// 测试服务器连接
  Future<bool> ping() async {
    if (!isConfigured) return false;
    try {
      final response = await _dio.get(
        '$_baseUrl/api/ping',
        options: Options(headers: _headers),
      );
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  /// 服务器管理员登录
  Future<bool> serverLogin(String username, String password) async {
    if (!isConfigured) return false;
    try {
      final response = await _dio.post(
        '$_baseUrl${ServerConfig.apiLogin}',
        data: {'username': username, 'password': password},
      );
      if (response.statusCode == 200 && response.data['token'] != null) {
        _token = response.data['token'] as String;
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// 从服务器获取人员列表
  Future<List<Person>> fetchPersons() async {
    if (!isConfigured) return [];
    try {
      final response = await _dio.get(
        '$_baseUrl${ServerConfig.apiPersons}',
        options: Options(headers: _headers),
      );
      final data = response.data as List;
      return data.map((json) => Person.fromMap(json as Map<String, dynamic>)).toList();
    } catch (e) {
      return [];
    }
  }

  /// 向服务器提交签到请求（在线模式人脸比对由服务器完成）
  Future<OnlineCheckinResult> checkin(
      String personIdNumber, List<double>? faceFeatures) async {
    if (!isConfigured) {
      return OnlineCheckinResult(
          success: false,
          message: '服务器未配置');
    }
    try {
      final response = await _dio.post(
        '$_baseUrl${ServerConfig.apiCheckin}',
        data: {
          'person_id_number': personIdNumber,
          'timestamp': DateTime.now().toIso8601String(),
        },
        options: Options(headers: _headers),
      );
      if (response.statusCode == 200) {
        return OnlineCheckinResult(
          success: true,
          message: response.data['message'] ?? '签到成功',
          personName: response.data['person_name'],
        );
      }
      return OnlineCheckinResult(
        success: false,
        message: response.data['message'] ?? '签到失败',
      );
    } on DioException catch (e) {
      return OnlineCheckinResult(
        success: false,
        message: '网络错误: ${e.message}',
      );
    }
  }

  /// 上传人脸特征到服务器
  Future<bool> uploadFaceFeature(
      String personIdNumber, List<double> features) async {
    if (!isConfigured) return false;
    try {
      final response = await _dio.post(
        '$_baseUrl${ServerConfig.apiFaces}',
        data: {
          'person_id_number': personIdNumber,
          'features': features,
        },
        options: Options(headers: _headers),
      );
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  /// 同步本地离线签到记录到服务器
  Future<SyncResult> syncRecords(List<AttendanceRecord> records) async {
    if (!isConfigured || records.isEmpty) {
      return SyncResult(success: 0, failed: 0, errors: []);
    }
    var success = 0;
    var failed = 0;
    final errors = <String>[];

    for (final record in records) {
      try {
        final response = await _dio.post(
          '$_baseUrl${ServerConfig.apiSync}',
          data: {
            'person_id_number': record.personIdNumber,
            'person_name': record.personName,
            'checkin_time': record.checkinTime.toIso8601String(),
            'project_id': record.projectId,
          },
          options: Options(headers: _headers),
        );
        if (response.statusCode == 200) {
          success++;
        } else {
          failed++;
          errors.add(
              '${record.personName}: 同步失败 (${response.statusCode})');
        }
      } catch (e) {
        failed++;
        errors.add('${record.personName}: $e');
      }
    }

    return SyncResult(success: success, failed: failed, errors: errors);
  }

  /// 获取服务器上的考勤记录
  Future<List<AttendanceRecord>> fetchServerRecords(int projectId) async {
    if (!isConfigured) return [];
    try {
      final response = await _dio.get(
        '$_baseUrl${ServerConfig.apiRecords}',
        queryParameters: {'project_id': projectId},
        options: Options(headers: _headers),
      );
      final data = response.data as List;
      return data
          .map((json) =>
              AttendanceRecord.fromMap(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      return [];
    }
  }
}

class OnlineCheckinResult {
  final bool success;
  final String message;
  final String? personName;

  OnlineCheckinResult({
    required this.success,
    required this.message,
    this.personName,
  });
}

class SyncResult {
  final int success;
  final int failed;
  final List<String> errors;

  SyncResult({
    required this.success,
    required this.failed,
    required this.errors,
  });
}
