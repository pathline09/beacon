import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../config/app_config.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService _authService = AuthService();

  bool _isLoggedIn = false;
  bool _isLoading = false;
  String? _errorMessage;
  String? _username;

  bool get isLoggedIn => _isLoggedIn;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String? get username => _username;

  /// 初始化：检查已登录状态 + 创建默认管理员
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    await _authService.createDefaultAdmin();
    _isLoggedIn = await _authService.isLoggedIn();
    _username = await _authService.getLoggedInUsername();

    _isLoading = false;
    notifyListeners();
  }

  /// 管理员登录
  Future<bool> login(String username, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final success = await _authService.login(username, password);
    if (success) {
      _isLoggedIn = true;
      _username = username;
      _errorMessage = null;
    } else {
      _isLoggedIn = false;
      _errorMessage = '用户名或密码错误';
    }

    _isLoading = false;
    notifyListeners();
    return success;
  }

  /// 修改密码
  Future<bool> changePassword(
      String oldPassword, String newPassword) async {
    final uname = _username ?? AppConfig.defaultAdminUsername;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final success =
        await _authService.changePassword(uname, oldPassword, newPassword);
    if (!success) {
      _errorMessage = '原密码错误';
    }

    _isLoading = false;
    notifyListeners();
    return success;
  }

  /// 登出
  Future<void> logout() async {
    await _authService.logout();
    _isLoggedIn = false;
    _username = null;
    _errorMessage = null;
    notifyListeners();
  }

  /// 清除错误信息
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
