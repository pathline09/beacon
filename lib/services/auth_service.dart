import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'database_helper.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final DatabaseHelper _db = DatabaseHelper();
  static const String _loginKey = 'admin_logged_in';
  static const String _loginUserKey = 'admin_username';

  String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    return sha256.convert(bytes).toString();
  }

  /// 管理员登录
  Future<bool> login(String username, String password) async {
    final db = await _db.database;
    final hash = _hashPassword(password);
    final result = await db.query(
      'admins',
      where: 'username = ? AND password_hash = ?',
      whereArgs: [username, hash],
    );
    if (result.isNotEmpty) {
      await setLoggedIn(true, username);
      return true;
    }
    return false;
  }

  /// 创建默认管理员账号（首次启动调用）
  Future<void> createDefaultAdmin() async {
    final db = await _db.database;
    final existing = await db.query('admins');
    if (existing.isEmpty) {
      await db.insert('admins', {
        'username': 'admin',
        'password_hash': _hashPassword('admin123'),
        'created_at': DateTime.now().toIso8601String(),
      });
    }
  }

  /// 修改密码
  Future<bool> changePassword(
      String username, String oldPassword, String newPassword) async {
    final db = await _db.database;
    final oldHash = _hashPassword(oldPassword);
    final result = await db.query(
      'admins',
      where: 'username = ? AND password_hash = ?',
      whereArgs: [username, oldHash],
    );
    if (result.isEmpty) return false;
    await db.update(
      'admins',
      {'password_hash': _hashPassword(newPassword)},
      where: 'username = ?',
      whereArgs: [username],
    );
    return true;
  }

  /// 检查登录状态
  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_loginKey) ?? false;
  }

  /// 获取当前登录的用户名
  Future<String?> getLoggedInUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_loginUserKey);
  }

  /// 设置登录状态
  Future<void> setLoggedIn(bool value, [String? username]) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_loginKey, value);
    if (username != null) {
      await prefs.setString(_loginUserKey, username);
    } else if (!value) {
      await prefs.remove(_loginUserKey);
    }
  }

  /// 登出
  Future<void> logout() async {
    await setLoggedIn(false);
  }
}
