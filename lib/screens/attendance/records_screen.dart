import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/app_config.dart';
import '../../config/app_theme.dart';
import '../../models/attendance.dart';
import '../../providers/attendance_provider.dart';

/// 考勤记录查看与导出界面
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  int? _selectedProjectId;
  List<AttendanceRecord> _records = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final attendance = context.read<AttendanceProvider>();
      if (attendance.activeProject != null) {
        setState(() => _selectedProjectId = attendance.activeProject!.id);
        _loadRecords(attendance.activeProject!.id!);
      }
    });
  }

  Future<void> _loadRecords(int projectId) async {
    setState(() => _isLoading = true);
    final attendance = context.read<AttendanceProvider>();
    _records = await attendance.getProjectRecords(projectId);
    setState(() => _isLoading = false);
  }

  Future<void> _exportRecords() async {
    if (_selectedProjectId == null) return;

    final attendance = context.read<AttendanceProvider>();
    final data = await attendance.exportRecords(_selectedProjectId!);

    if (data.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无记录可导出')),
      );
      return;
    }

    // 生成 CSV 字符串
    final buffer = StringBuffer();
    buffer.writeln('姓名,编号,签到时间');
    for (final row in data) {
      buffer.writeln(
          '${row['姓名']},${row['编号']},${row['签到时间']}');
    }

    // 写入临时文件并通过 share_plus 分享
    final tempDir = Directory.systemTemp;
    final file = File(
        '${tempDir.path}/考勤记录_${DateTime.now().millisecondsSinceEpoch}.csv');
    await file.writeAsString(buffer.toString(), flush: true);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '考勤记录导出',
    );
  }

  @override
  Widget build(BuildContext context) {
    final attendance = context.watch<AttendanceProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('考勤记录'),
        actions: [
          IconButton(
            icon: const Icon(Icons.file_download),
            tooltip: '导出',
            onPressed: _records.isEmpty ? null : _exportRecords,
          ),
        ],
      ),
      body: Column(
        children: [
          // 项目选择器
          Container(
            padding: const EdgeInsets.all(16),
            color: AppTheme.primaryColor.withAlpha(13),
            child: DropdownButtonFormField<int>(
              initialValue: _selectedProjectId,
              decoration: const InputDecoration(
                labelText: '选择考勤项目',
                prefixIcon: Icon(Icons.folder_open),
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              items: attendance.projects.map((p) {
                return DropdownMenuItem<int>(
                  value: p.id,
                  child: Row(
                    children: [
                      Text(p.name),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: p.mode == AttendanceMode.online
                              ? Colors.blue[50]
                              : Colors.orange[50],
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.mode == AttendanceMode.online ? '在线' : '离线',
                          style: TextStyle(
                            fontSize: 10,
                            color: p.mode == AttendanceMode.online
                                ? Colors.blue[700]
                                : Colors.orange[700],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedProjectId = value);
                  _loadRecords(value);
                }
              },
            ),
          ),
          // 记录列表
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _records.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.history,
                                size: 80, color: Colors.grey[400]),
                            const SizedBox(height: 16),
                            Text(
                              '暂无签到记录',
                              style: TextStyle(
                                fontSize: 18,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () =>
                            _loadRecords(_selectedProjectId ?? 0),
                        child: ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: _records.length,
                          itemBuilder: (context, index) {
                            final record = _records[index];
                            return _buildRecordCard(record);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordCard(AttendanceRecord record) {
    final time = record.checkinTime;
    final timeStr =
        '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')} '
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.successColor.withValues(alpha: 0.1),
          child: const Icon(Icons.check, color: AppTheme.successColor),
        ),
        title: Text(
          record.personName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '编号: ${_maskId(record.personIdNumber)}',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
            Text(
              timeStr,
              style: TextStyle(fontSize: 12, color: Colors.grey[500]),
            ),
          ],
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: record.mode == AttendanceMode.online
                ? Colors.blue[50]
                : Colors.orange[50],
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            record.mode == AttendanceMode.online ? '在线' : '离线',
            style: TextStyle(
              fontSize: 12,
              color: record.mode == AttendanceMode.online
                  ? Colors.blue[700]
                  : Colors.orange[700],
            ),
          ),
        ),
      ),
    );
  }

  String _maskId(String idNumber) {
    // 只显示前3位和后4位，其余用 * 替代
    if (idNumber.length <= 7) return idNumber;
    return '${idNumber.substring(0, 3)}****${idNumber.substring(idNumber.length - 4)}';
  }
}
