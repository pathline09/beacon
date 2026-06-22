import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../config/app_config.dart';
import '../../models/attendance.dart';
import '../../providers/attendance_provider.dart';
import '../../providers/online_provider.dart';

class CreateProjectScreen extends StatefulWidget {
  const CreateProjectScreen({super.key});

  @override
  State<CreateProjectScreen> createState() => _CreateProjectScreenState();
}

class _CreateProjectScreenState extends State<CreateProjectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  final _serverUrlController = TextEditingController();
  AttendanceMode _selectedMode = AttendanceMode.offline;
  bool _isTesting = false;
  bool? _isConnected;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _serverUrlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final url = _serverUrlController.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入服务器地址')),
      );
      return;
    }

    setState(() {
      _isTesting = true;
      _isConnected = null;
    });

    final online = context.read<OnlineProvider>();
    final result = await online.connectToServer(url);

    if (!mounted) return;
    setState(() {
      _isConnected = result;
      _isTesting = false;
    });
  }

  Future<void> _createProject() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedMode == AttendanceMode.online) {
      if (_serverUrlController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('在线模式必须填写服务器地址')),
        );
        return;
      }
    }

    final project = AttendanceProject(
      name: _nameController.text.trim(),
      mode: _selectedMode,
      serverUrl: _selectedMode == AttendanceMode.online
          ? _serverUrlController.text.trim()
          : null,
      description: _descController.text.trim(),
    );

    final provider = context.read<AttendanceProvider>();
    final success = await provider.createProject(project);

    if (!mounted) return;

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('项目创建成功'),
          backgroundColor: AppTheme.successColor,
        ),
      );
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage ?? '创建失败'),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('新建考勤项目'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 项目名称
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: '项目名称 *',
                  hintText: '例如: 2024秋季班出勤',
                  prefixIcon: Icon(Icons.folder_open),
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? '请输入项目名称' : null,
              ),
              const SizedBox(height: 20),

              // 项目描述
              TextFormField(
                controller: _descController,
                decoration: const InputDecoration(
                  labelText: '项目描述（选填）',
                  hintText: '例如: 每天上午8:00-11:30的课堂签到',
                  prefixIcon: Icon(Icons.description),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 24),

              // 工作模式选择
              const Text(
                '工作模式',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildModeCard(
                      icon: Icons.wifi_off,
                      title: '离线模式',
                      subtitle: '数据存储在本地设备',
                      selected: _selectedMode == AttendanceMode.offline,
                      onTap: () =>
                          setState(() => _selectedMode = AttendanceMode.offline),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildModeCard(
                      icon: Icons.lan,
                      title: '在线(局域网)模式',
                      subtitle: '连接局域网服务器',
                      selected: _selectedMode == AttendanceMode.online,
                      onTap: () =>
                          setState(() => _selectedMode = AttendanceMode.online),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // 在线模式的服务器配置
              if (_selectedMode == AttendanceMode.online) ...[
                const Text(
                  '服务器配置',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _serverUrlController,
                        decoration: const InputDecoration(
                          labelText: '服务器地址 *',
                          hintText: 'http://192.168.1.100:8080',
                          prefixIcon: Icon(Icons.dns),
                        ),
                        keyboardType: TextInputType.url,
                        validator: (v) {
                          if (_selectedMode == AttendanceMode.online &&
                              (v == null || v.trim().isEmpty)) {
                            return '请输入服务器地址';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _isTesting ? null : _testConnection,
                      icon: _isTesting
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2),
                            )
                          : Icon(
                              _isConnected == null
                                  ? Icons.touch_app
                                  : _isConnected!
                                      ? Icons.check_circle
                                      : Icons.error,
                            ),
                      label: const Text('测试连接'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            _isConnected == null
                                ? AppTheme.primaryColor
                                : _isConnected!
                                    ? AppTheme.successColor
                                    : AppTheme.errorColor,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_isConnected == true)
                  const Text(
                    '✓ 连接成功',
                    style: TextStyle(color: AppTheme.successColor),
                  )
                else if (_isConnected == false)
                  const Text(
                    '✗ 无法连接，请检查地址和网络',
                    style: TextStyle(color: AppTheme.errorColor),
                  ),
              ],
              const SizedBox(height: 32),

              // 创建按钮
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _createProject,
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('创建项目', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(
            color: selected ? AppTheme.primaryColor : Colors.grey[300]!,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? AppTheme.primaryColor.withValues(alpha: 0.05)
              : Colors.white,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.primaryColor.withValues(alpha: 0.1)
                    : Colors.grey[100],
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 32,
                color: selected ? AppTheme.primaryColor : Colors.grey[500],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: selected
                    ? AppTheme.primaryColor
                    : AppTheme.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey[600],
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
