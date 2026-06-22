import 'package:flutter/material.dart';
import '../models/attendance.dart';
import '../services/online_service.dart';

class OnlineProvider extends ChangeNotifier {
  final OnlineService _onlineService = OnlineService();

  bool _isConnected = false;
  bool _isLoggedIn = false;
  bool _isLoading = false;
  String? _errorMessage;

  bool get isConnected => _isConnected;
  bool get isLoggedIn => _isLoggedIn;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  OnlineService get service => _onlineService;

  /// 配置服务器并测试连接
  Future<bool> connectToServer(String serverUrl) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    _onlineService.configure(serverUrl);
    _isConnected = await _onlineService.ping();

    if (!_isConnected) {
      _errorMessage = '无法连接到服务器，请检查地址和网络';
    }

    _isLoading = false;
    notifyListeners();
    return _isConnected;
  }

  /// 登录服务器
  Future<bool> login(String username, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    _isLoggedIn = await _onlineService.serverLogin(username, password);

    if (!_isLoggedIn) {
      _errorMessage = '服务器登录失败';
    }

    _isLoading = false;
    notifyListeners();
    return _isLoggedIn;
  }

  /// 在线签到
  Future<OnlineCheckinResult> checkin(String personIdNumber) async {
    return await _onlineService.checkin(personIdNumber, null);
  }

  /// 同步离线记录
  Future<SyncResult> syncRecords(List<AttendanceRecord> records) async {
    return await _onlineService.syncRecords(records);
  }

  /// 上传人脸特征
  Future<bool> uploadFaceFeature(
      String personIdNumber, List<double> features) async {
    return await _onlineService.uploadFaceFeature(personIdNumber, features);
  }

  /// 断开连接
  void disconnect() {
    _isConnected = false;
    _isLoggedIn = false;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
