import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../config/app_theme.dart';
import '../../models/person.dart';
import '../../providers/person_provider.dart';
import '../attendance/face_collection_screen.dart';

class PersonListScreen extends StatefulWidget {
  const PersonListScreen({super.key});

  @override
  State<PersonListScreen> createState() => _PersonListScreenState();
}

class _PersonListScreenState extends State<PersonListScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PersonProvider>().loadPersons();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showAddPersonDialog() {
    final nameCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加人员'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '姓名',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? '请输入姓名' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: idCtrl,
                decoration: const InputDecoration(
                  labelText: '编号',
                  border: OutlineInputBorder(),
                ),
                maxLength: null,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return '编号不能为空';
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              final error = await context
                  .read<PersonProvider>()
                  .addPerson(nameCtrl.text.trim(), idCtrl.text.trim());
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(error ?? '添加成功'),
                  backgroundColor: error == null ? Colors.green : Colors.red,
                ),
              );
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  void _showImportDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入人员'),
        content: const Text('选择导入方式'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _importExcelOrCsv();
            },
            child: const Text('Excel / CSV'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _importJsonFromFile();
            },
            child: const Text('JSON 文件'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _showJsonPasteDialog();
            },
            child: const Text('粘贴 JSON'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _viewTemplate();
            },
            child: const Text('查看模板'),
          ),
        ],
      ),
    );
  }

  Future<void> _importJsonFromFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result == null || result.files.isEmpty) return;
    final filePath = result.files.single.path;
    if (filePath == null) return;

    final provider = context.read<PersonProvider>();
    final importResult = await provider.importFromJson(filePath);
    if (!mounted) return;
    _showImportResult(importResult);
  }

  void _showJsonPasteDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('粘贴 JSON 数据'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: '[{"name": "张三", "id_number": "110101199001011234"}, ...]',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          ElevatedButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              final provider = context.read<PersonProvider>();
              final importResult = await provider.importFromJsonString(ctrl.text);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _showImportResult(importResult);
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
  }

  void _viewTemplate() async {
    final template = await context.read<PersonProvider>().loadTemplateJson();
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('JSON 模板'),
        content: SizedBox(
          width: double.maxFinite,
          child: SelectableText(
            template,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  void _showImportResult(ImportResult importResult) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入结果'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('成功导入: ${importResult.importedCount} 人'),
            if (importResult.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('错误:', style: TextStyle(color: AppTheme.errorColor)),
              ...importResult.errors.take(10).map((e) => Text('• $e', style: const TextStyle(fontSize: 12))),
              if (importResult.errors.length > 10)
                Text('... 共 ${importResult.errors.length} 条错误'),
            ],
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _importExcelOrCsv() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls', 'csv'],
    );

    if (result == null || result.files.isEmpty) return;

    final filePath = result.files.single.path;
    if (filePath == null) return;

    final isExcel = filePath.endsWith('.xlsx') || filePath.endsWith('.xls');
    final provider = context.read<PersonProvider>();

    ImportResult importResult;
    if (isExcel) {
      importResult = await provider.importFromExcel(filePath);
    } else {
      importResult = await provider.importFromCsv(filePath);
    }

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入结果'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('成功导入: ${importResult.importedCount} 人'),
            if (importResult.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('错误:',
                  style: TextStyle(color: AppTheme.errorColor)),
              ...importResult.errors.take(10).map((e) => Text(
                    '• $e',
                    style: const TextStyle(fontSize: 12),
                  )),
              if (importResult.errors.length > 10)
                Text('... 共 ${importResult.errors.length} 条错误'),
            ],
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PersonProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('人员管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add),
            tooltip: '手动添加',
            onPressed: _showAddPersonDialog,
          ),
          IconButton(
            icon: const Icon(Icons.file_upload),
            tooltip: '导入名单',
            onPressed: _showImportDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          // 统计信息
          _buildStatsBar(provider),
          // 搜索栏
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索姓名或编号...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          provider.search('');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
              ),
              onChanged: provider.search,
            ),
          ),
          // 人员列表
          Expanded(
            child: provider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : provider.persons.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.people_outline,
                                size: 80, color: Colors.grey[400]),
                            const SizedBox(height: 16),
                            Text(
                              '暂无人员',
                              style: TextStyle(
                                  fontSize: 18, color: Colors.grey[600]),
                            ),
                            const SizedBox(height: 8),
                            ElevatedButton.icon(
                              onPressed: _showImportDialog,
                              icon: const Icon(Icons.file_upload),
                              label: const Text('导入名单'),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => provider.loadPersons(),
                        child: ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: provider.persons.length,
                          itemBuilder: (context, index) {
                            final person = provider.persons[index];
                            return _buildPersonCard(context, person);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsBar(PersonProvider provider) {
    return FutureBuilder<Map<String, int>>(
      future: provider.getStatistics(),
      builder: (context, snapshot) {
        final data = snapshot.data ?? {'total': 0, 'noFace': 0};
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: AppTheme.primaryColor.withValues(alpha: 0.05),
          child: Row(
            children: [
              _buildStatChip('总人数', data['total'] ?? 0, AppTheme.primaryColor),
              const SizedBox(width: 16),
              _buildStatChip(
                  '待采集', data['noFace'] ?? 0, AppTheme.warningColor),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count ',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 14, color: color.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonCard(BuildContext context, Person person) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: person.hasFace
              ? AppTheme.successColor.withValues(alpha: 0.1)
              : AppTheme.warningColor.withValues(alpha: 0.1),
          child: Icon(
            person.hasFace ? Icons.face : Icons.face_retouching_off,
            color: person.hasFace ? AppTheme.successColor : AppTheme.warningColor,
            size: 28,
          ),
        ),
        title: Text(
          person.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '编号: ${_maskIdNumber(person.idNumber)}',
          style: TextStyle(fontSize: 13, color: Colors.grey[600]),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!person.hasFace)
              IconButton(
                icon: const Icon(Icons.camera_alt,
                    color: AppTheme.warningColor),
                tooltip: '采集人脸',
                onPressed: () => _navigateToFaceCollection(context, person),
              )
            else
              IconButton(
                icon: const Icon(Icons.refresh,
                    color: AppTheme.primaryColor),
                tooltip: '重新采集人脸',
                onPressed: () => _navigateToFaceCollection(context, person),
              ),
            PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == 'delete') {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('删除人员'),
                      content: Text(
                          '确定删除「${person.name}」及其人脸数据吗？'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.red),
                          child: const Text('删除'),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true && context.mounted) {
                    await context
                        .read<PersonProvider>()
                        .deletePerson(person.idNumber);
                  }
                }
              },
              itemBuilder: (ctx) => [
                if (!person.hasFace)
                  const PopupMenuItem(
                    value: 'collect',
                    child: Row(
                      children: [
                        Icon(Icons.camera_alt, size: 20),
                        SizedBox(width: 8),
                        Text('采集人脸'),
                      ],
                    ),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline,
                          size: 20, color: Colors.red),
                      SizedBox(width: 8),
                      Text('删除', style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        onTap: person.hasFace
            ? () => _navigateToFaceCollection(context, person)
            : null,
      ),
    );
  }

  void _navigateToFaceCollection(BuildContext context, Person person) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FaceCollectionScreen(person: person),
      ),
    );
  }

  String _maskIdNumber(String idNumber) {
    // 只显示前3位和后4位，其余用 * 替代
    if (idNumber.length <= 7) return idNumber;
    return '${idNumber.substring(0, 3)}****${idNumber.substring(idNumber.length - 4)}';
  }
}
