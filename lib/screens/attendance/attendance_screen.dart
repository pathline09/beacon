import 'dart:async';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../config/app_theme.dart';
import '../../models/attendance.dart';
import '../../models/person.dart';
import '../../services/face_recognition_service.dart';
import '../../widgets/camera_selector_dialog.dart';
import '../../services/face_feature_service.dart';
import '../../services/person_service.dart';
import '../../providers/attendance_provider.dart';
import '../../providers/online_provider.dart';

/// 考勤签到核心界面 —— 实时人脸识别考勤
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen>
    with WidgetsBindingObserver {
  final FaceRecognitionService _recognitionService = FaceRecognitionService();
  final FaceFeatureService _featureService = FaceFeatureService();
  final PersonService _personService = PersonService();

  // 非 Windows: CameraController
  CameraController? _controller;
  bool _isCameraReady = false;
  bool _isProcessing = false;

  // 识别结果
  String? _resultName;
  String? _resultDetail;
  bool? _resultSuccess;
  bool _resultVisible = false;
  Timer? _resultTimer;

  // 帧跳过
  int _frameSkipCounter = 0;
  static const int _frameSkipMax = 15;

  // Windows 拍照轮询
  Timer? _pollTimer;
  static const Duration _pollInterval = Duration(milliseconds: 600);

  // 调试
  String? _debugInfo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkActiveProject();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resultTimer?.cancel();
    _pollTimer?.cancel();
    // Windows 相机由 FaceRecognitionService 单例管理，不在此 dispose
    if (!FaceRecognitionService.isWindows) {
      _recognitionService.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      _pollTimer?.cancel();
      if (!FaceRecognitionService.isWindows) {
        _controller?.dispose();
        _controller = null;
      }
      _isCameraReady = false;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _checkActiveProject() async {
    final attendance = context.read<AttendanceProvider>();
    if (attendance.activeProject == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('请先在"考勤项目"中设置活跃项目'),
          action: SnackBarAction(
            label: '前往',
            onPressed: () => Navigator.pop(context),
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    } else {
      await _initCamera();
    }
  }

  Future<void> _initCamera() async {
    final hasPermission = await _recognitionService.requestCameraPermission();
    if (!hasPermission) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('需要相机权限才能进行人脸识别考勤')),
      );
      return;
    }

    await _recognitionService.initFaceDetector();

    if (FaceRecognitionService.isWindows) {
      await _initCameraWindows();
    } else {
      await _initCameraMobile();
    }
  }

  // ─── Windows: CameraPlatform 底层 API ───

  Future<void> _initCameraWindows() async {
    // 逐个尝试直到成功
    final result = await _recognitionService.autoInitCameraWindows();

    if (result.success) {
      setState(() {
        _debugInfo = '✅ ${result.camera.name}';
        _isCameraReady = true;
      });
      _startPolling();
      return;
    }

    // 全部失败 → 弹出选择器
    final cameras = await availableCameras();
    if (!mounted) return;

    final picked = await CameraSelectorDialog.show(
      context, cameras,
      debugInfo: result.errorDetail,
    );

    if (picked == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未选择摄像头')),
      );
      return;
    }

    setState(() => _debugInfo = '正在尝试 ${picked.name}...');

    final retry = await _recognitionService.initializeCameraWindows(
      camera: picked,
      resolutionPreset: ResolutionPreset.low,
    );

    if (retry.success) {
      setState(() {
        _debugInfo = '✅ ${picked.name}';
        _isCameraReady = true;
      });
      _startPolling();
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${picked.name} 失败: ${retry.errorDetail}')),
      );
    }
  }

  // ─── 非 Windows: CameraController ───

  Future<void> _initCameraMobile() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      final frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      _controller = CameraController(
        frontCamera,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await _controller!.initialize();
      if (!mounted) return;

      setState(() => _isCameraReady = true);
      _controller!.startImageStream(_processCameraImage);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('相机初始化失败: $e')),
        );
      }
    }
  }

  // ─── 帧流处理（非 Windows）───

  void _processCameraImage(CameraImage image) {
    if (_isProcessing || !_isCameraReady) return;
    _frameSkipCounter++;
    if (_frameSkipCounter < _frameSkipMax) return;
    _frameSkipCounter = 0;
    _doRecognition(image);
  }

  // ─── Windows 轮询 ───

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) => _doRecognitionPoll());
  }

  Future<void> _doRecognitionPoll() async {
    if (_isProcessing) return;
    _isProcessing = true;

    try {
      final faces = await _recognitionService.takePictureForDetectionWindows();
      if (faces.isEmpty) {
        _hideResult();
        _isProcessing = false;
        return;
      }

      final detected = faces.first;
      final embedding = await _recognitionService.getFaceEmbedding(detected);
      if (embedding == null) {
        _showResultMessage(success: false, detail: '无法提取人脸特征');
        _isProcessing = false;
        return;
      }

      final matches = await _featureService.matchFace(
        embedding, AppConfig.faceMatchThreshold,
      );

      if (matches.isEmpty) {
        _showResultMessage(success: false, detail: '未识别到有效人员');
        _isProcessing = false;
        return;
      }

      final bestMatch = matches.first;
      final person = await _personService.getPersonByIdNumber(bestMatch.idNumber);
      if (person == null) {
        _showResultMessage(success: false, detail: '人脸不匹配');
        _isProcessing = false;
        return;
      }

      final attendance = context.read<AttendanceProvider>();
      final activeProject = attendance.activeProject;
      if (activeProject != null && activeProject.mode == AttendanceMode.online) {
        await _handleOnlineCheckin(person);
      } else {
        await _handleOfflineCheckin(person);
      }
    } catch (e) {
      _showResultMessage(success: false, detail: '识别错误');
    } finally {
      _isProcessing = false;
    }
  }

  // ─── 共用识别流程 ───

  Future<void> _doRecognition(CameraImage image) async {
    if (_isProcessing) return;
    _isProcessing = true;

    try {
      final detectedFaces = await _recognitionService.detectFacesFromCameraImage(image);
      if (detectedFaces.isEmpty) { _hideResult(); _isProcessing = false; return; }

      final detected = detectedFaces.first;
      final embedding = await _recognitionService.getFaceEmbedding(detected);
      if (embedding == null) {
        _showResultMessage(success: false, detail: '无法提取人脸特征');
        _isProcessing = false; return;
      }

      final matches = await _featureService.matchFace(embedding, AppConfig.faceMatchThreshold);
      if (matches.isEmpty) {
        _showResultMessage(success: false, detail: '未识别到有效人员');
        _isProcessing = false; return;
      }

      final person = await _personService.getPersonByIdNumber(matches.first.idNumber);
      if (person == null) {
        _showResultMessage(success: false, detail: '人脸不匹配');
        _isProcessing = false; return;
      }

      final attendance = context.read<AttendanceProvider>();
      final activeProject = attendance.activeProject;
      if (activeProject != null && activeProject.mode == AttendanceMode.online) {
        await _handleOnlineCheckin(person);
      } else {
        await _handleOfflineCheckin(person);
      }
    } catch (e) {
      _showResultMessage(success: false, detail: '识别错误');
    } finally {
      _isProcessing = false;
    }
  }

  Future<void> _handleOfflineCheckin(Person person) async {
    final attendance = context.read<AttendanceProvider>();
    final activeProject = attendance.activeProject;
    if (activeProject == null) return;

    final alreadyCheckedIn = await attendance.hasCheckedInToday(person.idNumber);
    if (alreadyCheckedIn) {
      _showResultMessage(success: true, name: person.name, detail: '今日已签到');
      return;
    }

    final record = AttendanceRecord(
      projectId: activeProject.id!,
      personName: person.name,
      personIdNumber: person.idNumber,
      checkinTime: DateTime.now(),
      mode: AttendanceMode.offline,
    );
    await attendance.addRecord(record);
    _showResultMessage(success: true, name: person.name, detail: '签到成功');
  }

  Future<void> _handleOnlineCheckin(Person person) async {
    final online = context.read<OnlineProvider>();
    if (!online.isConnected) {
      _showResultMessage(success: false, detail: '服务器未连接');
      return;
    }
    final result = await online.checkin(person.idNumber);
    _showResultMessage(
      success: result.success,
      name: result.personName ?? person.name,
      detail: result.message,
    );
  }

  void _showResultMessage({required bool success, String? name, String? detail}) {
    _resultTimer?.cancel();
    setState(() {
      _resultSuccess = success;
      _resultName = name;
      _resultDetail = detail;
      _resultVisible = true;
    });
    _resultTimer = Timer(const Duration(seconds: 3), _hideResult);
  }

  void _hideResult() {
    _resultTimer?.cancel();
    if (_resultVisible) setState(() => _resultVisible = false);
  }

  // ─── UI ───

  @override
  Widget build(BuildContext context) {
    final attendance = context.watch<AttendanceProvider>();
    final activeProject = attendance.activeProject;

    return Scaffold(
      appBar: AppBar(
        title: Text(activeProject?.name ?? '人脸识别考勤'),
        actions: [
          if (_debugInfo != null)
            GestureDetector(
              onTap: () => _showDebugDialog(),
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _isCameraReady ? Colors.green.shade700 : Colors.red.shade700,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _debugInfo!.length > 30 ? '${_debugInfo!.substring(0, 28)}…' : _debugInfo!,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
          Container(
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  activeProject?.mode == AttendanceMode.online ? Icons.wifi : Icons.wifi_off,
                  color: Colors.white, size: 16,
                ),
                const SizedBox(width: 4),
                Text(
                  activeProject?.mode == AttendanceMode.online ? '在线' : '离线',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTodayStats(attendance),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_isCameraReady)
                  _buildPreview()
                else
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        const Text('正在启动摄像头...'),
                        if (_debugInfo != null) ...[
                          const SizedBox(height: 8),
                          Text(_debugInfo!, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ],
                    ),
                  ),
                if (_isCameraReady)
                  CustomPaint(painter: _DetectionOverlayPainter()),
                if (_resultVisible)
                  Positioned(
                    left: 16, right: 16, bottom: 80,
                    child: _buildResultBanner(),
                  ),
              ],
            ),
          ),
          _buildBottomBar(attendance),
        ],
      ),
    );
  }

  Widget _buildPreview() {
    if (FaceRecognitionService.isWindows) {
      final size = _recognitionService.previewSize;
      if (size != null && size.width > 0) {
        return AspectRatio(
          aspectRatio: size.width / size.height,
          child: _recognitionService.buildPreviewWindows(),
        );
      }
      return const Center(child: Text('初始化预览中...'));
    }
    // 非 Windows: CameraPreview
    if (_controller != null) return CameraPreview(_controller!);
    return const SizedBox.shrink();
  }

  void _showDebugDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('摄像头调试'),
        content: Text(_debugInfo ?? '无'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        ],
      ),
    );
  }

  Widget _buildTodayStats(AttendanceProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppTheme.primaryColor.withAlpha(13),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildStatItem('今日签到', '${provider.todayRecords.length} 人', Icons.how_to_reg, AppTheme.successColor),
          Container(width: 1, height: 36, color: Colors.grey[300]),
          _buildStatItem('活跃项目', provider.activeProject?.name ?? '无', Icons.folder_open, AppTheme.primaryColor),
          Container(width: 1, height: 36, color: Colors.grey[300]),
          _buildStatItem('模式',
              provider.activeProject?.mode == AttendanceMode.online ? '在线' : '离线',
              provider.activeProject?.mode == AttendanceMode.online ? Icons.wifi : Icons.wifi_off,
              AppTheme.textSecondary),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
            Text(label, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
          ],
        ),
      ],
    );
  }

  Widget _buildResultBanner() {
    final isSuccess = _resultSuccess ?? false;
    final isDuplicate = _resultDetail == '今日已签到';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: isDuplicate
            ? AppTheme.warningColor
            : isSuccess
                ? AppTheme.successColor
                : AppTheme.errorColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDuplicate ? Icons.info : isSuccess ? Icons.check_circle : Icons.cancel,
            color: Colors.white, size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_resultName != null)
                  Text(_resultName!, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                if (_resultDetail != null)
                  Text(_resultDetail!, style: const TextStyle(color: Colors.white70, fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(AttendanceProvider provider) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: Colors.grey[200]!, offset: const Offset(0, -2), blurRadius: 4),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                provider.loadTodayRecords();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已刷新今日记录')),
                );
              },
              icon: const Icon(Icons.refresh),
              label: const Text('刷新'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: ElevatedButton.icon(
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const TodayRecordsView())),
              icon: const Icon(Icons.list_alt),
              label: const Text('今日记录'),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// 检测覆盖层
class _DetectionOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.accentColor.withAlpha(153)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: 220, height: 280,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)), paint);

    const cornerLen = 30.0;
    final accentPaint = Paint()
      ..color = AppTheme.primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    final points = [
      (Offset(rect.left, rect.top + cornerLen), Offset(rect.left, rect.top),
          Offset(rect.left + cornerLen, rect.top)),
      (Offset(rect.right - cornerLen, rect.top), Offset(rect.right, rect.top),
          Offset(rect.right, rect.top + cornerLen)),
      (Offset(rect.left, rect.bottom - cornerLen), Offset(rect.left, rect.bottom),
          Offset(rect.left + cornerLen, rect.bottom)),
      (Offset(rect.right - cornerLen, rect.bottom), Offset(rect.right, rect.bottom),
          Offset(rect.right, rect.bottom - cornerLen)),
    ];

    for (final (p1, p2, p3) in points) {
      canvas.drawLine(p1, p2, accentPaint);
      canvas.drawLine(p2, p3, accentPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 今日签到记录快捷视图
class TodayRecordsView extends StatelessWidget {
  const TodayRecordsView({super.key});

  @override
  Widget build(BuildContext context) {
    final attendance = context.watch<AttendanceProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('今日签到记录')),
      body: attendance.todayRecords.isEmpty
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.event_busy, size: 80, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('今日暂无签到记录', style: TextStyle(fontSize: 18, color: Colors.grey)),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: attendance.todayRecords.length,
              itemBuilder: (context, index) {
                final r = attendance.todayRecords[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.successColor.withAlpha(25),
                      child: const Icon(Icons.check, color: AppTheme.successColor),
                    ),
                    title: Text(r.personName, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${r.checkinTime.hour.toString().padLeft(2, '0')}:${r.checkinTime.minute.toString().padLeft(2, '0')}:${r.checkinTime.second.toString().padLeft(2, '0')}',
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: r.mode == AttendanceMode.online ? Colors.blue[50] : Colors.orange[50],
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        r.mode == AttendanceMode.online ? '在线' : '离线',
                        style: TextStyle(
                          fontSize: 12,
                          color: r.mode == AttendanceMode.online ? Colors.blue[700] : Colors.orange[700],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
