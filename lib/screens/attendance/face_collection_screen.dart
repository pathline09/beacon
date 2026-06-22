import 'dart:async';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../models/person.dart';
import '../../services/face_recognition_service.dart';
import '../../services/face_feature_service.dart';
import '../../providers/person_provider.dart';
import '../../widgets/camera_selector_dialog.dart';

/// 人脸采集界面 —— 为已有名册的人员采集人脸嵌入
class FaceCollectionScreen extends StatefulWidget {
  final Person person;

  const FaceCollectionScreen({super.key, required this.person});

  @override
  State<FaceCollectionScreen> createState() => _FaceCollectionScreenState();
}

class _FaceCollectionScreenState extends State<FaceCollectionScreen>
    with WidgetsBindingObserver {
  final FaceRecognitionService _recognitionService = FaceRecognitionService();
  final FaceFeatureService _featureService = FaceFeatureService();

  // 非 Windows: CameraController
  CameraController? _controller;
  bool _isCameraReady = false;
  bool _isProcessing = false;
  String _guideText = '请将人脸对准取景框';
  bool _isQualityGood = false;

  // 帧跳过
  int _frameSkipCounter = 0;
  static const int _frameSkipMax = 10;

  // Windows 拍照轮询
  Timer? _pollTimer;
  static const Duration _pollInterval = Duration(milliseconds: 500);

  // 调试
  String? _debugInfo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _controller?.dispose();
    _controller = null;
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

  Future<void> _initCamera() async {
    final hasPermission = await _recognitionService.requestCameraPermission();
    if (!hasPermission) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('需要相机权限才能采集人脸')),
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
        const SnackBar(content: Text('未选择摄像头，无法采集人脸')),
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
        ResolutionPreset.high,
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

  // ─── Windows 轮询 ───

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) => _checkFaceQualityPoll());
  }

  void _stopPolling() {
    _pollTimer?.cancel();
  }

  Future<void> _checkFaceQualityPoll() async {
    if (_isProcessing || !_isCameraReady) return;

    try {
      final faces = await _recognitionService.takePictureForDetectionWindows();
      if (faces.isEmpty) {
        if (_guideText != '未检测到人脸') {
          setState(() {
            _guideText = '未检测到人脸';
            _isQualityGood = false;
          });
        }
        return;
      }

      setState(() {
        _isQualityGood = true;
        _guideText = '已检测到人脸，可以采集';
      });
    } catch (_) {}
  }

  // ─── 非 Windows 帧流 ───

  void _processCameraImage(CameraImage image) {
    if (_isProcessing || !_isCameraReady) return;

    _frameSkipCounter++;
    if (_frameSkipCounter < _frameSkipMax) return;
    _frameSkipCounter = 0;

    _checkFaceQuality(image);
  }

  Future<void> _checkFaceQuality(CameraImage image) async {
    final detectedFaces = await _recognitionService.detectFacesFromCameraImage(image);

    if (detectedFaces.isEmpty) {
      if (_guideText != '未检测到人脸') {
        setState(() { _guideText = '未检测到人脸'; _isQualityGood = false; });
      }
      return;
    }

    setState(() {
      _isQualityGood = true;
      _guideText = '已检测到人脸，可以采集';
    });
  }

  // ─── 拍照采集 ───

  Future<void> _captureFace() async {
    if (!_isQualityGood || _isProcessing) return;

    setState(() { _isProcessing = true; _guideText = '正在采集人脸...'; });
    debugPrint('[Collect] 开始采集');

    try {
      if (FaceRecognitionService.isWindows) {
        _stopPolling();
      } else {
        await _controller?.stopImageStream();
      }

      // 拍照：Windows 用底层 API，其他用 CameraController
      late String imagePath;
      if (FaceRecognitionService.isWindows) {
        debugPrint('[Collect] Windows 拍照...');
        final xfile = await _recognitionService.takePictureWindows();
        if (xfile == null) {
          debugPrint('[Collect] 拍照失败');
          _onCaptureFail('拍照失败');
          return;
        }
        imagePath = xfile.path;
        debugPrint('[Collect] 照片路径: $imagePath');
      } else {
        final photo = await _controller!.takePicture();
        imagePath = photo.path;
      }

      debugPrint('[Collect] 检测人脸...');
      final detectedFaces = await _recognitionService.detectFacesFromFile(imagePath);
      if (detectedFaces.isEmpty) {
        debugPrint('[Collect] 拍照检测人脸失败');
        _onCaptureFail('未检测到人脸，请重新对准');
        return;
      }

      debugPrint('[Collect] 提取特征...');
      final embedding = await _recognitionService.getFaceEmbedding(detectedFaces.first);
      if (embedding == null) {
        debugPrint('[Collect] 提取特征返回 null');
        _onCaptureFail('提取特征失败，请重试');
        return;
      }

      debugPrint('[Collect] 保存嵌入...');
      await _featureService.replaceEmbedding(widget.person.idNumber, embedding);

      final provider = context.read<PersonProvider>();
      await provider.updateFaceInfo(widget.person.idNumber, imagePath);

      if (!mounted) return;

      debugPrint('[Collect] ✅ 采集完成');
      setState(() => _guideText = '✓ 人脸采集成功！');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${widget.person.name} 人脸采集成功'),
          backgroundColor: AppTheme.successColor,
        ),
      );

      await Future.delayed(const Duration(seconds: 1));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('[Collect] 异常: $e');
      _onCaptureFail('采集失败: $e');
    }
  }

  void _onCaptureFail(String msg) {
    if (!mounted) return;
    setState(() { _isProcessing = false; _guideText = msg; });
    if (FaceRecognitionService.isWindows) {
      _startPolling();
    } else {
      _controller?.startImageStream(_processCameraImage);
    }
  }

  // ─── UI ───

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('采集人脸 - ${widget.person.name}'),
        actions: [
          if (_debugInfo != null)
            GestureDetector(
              onTap: () {
                showDialog(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('摄像头调试'),
                    content: Text(_debugInfo!),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
                    ],
                  ),
                );
              },
              child: Container(
                margin: const EdgeInsets.only(right: 12),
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
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            color: AppTheme.primaryColor.withAlpha(13),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppTheme.warningColor.withAlpha(25),
                  child: const Icon(Icons.person, color: AppTheme.warningColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.person.name,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('编号: ${widget.person.idNumber}',
                          style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                    ],
                  ),
                ),
              ],
            ),
          ),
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
                if (_isCameraReady) CustomPaint(painter: _FaceGuidePainter()),
                Positioned(
                  bottom: 40, left: 16, right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    decoration: BoxDecoration(
                      color: _isProcessing
                          ? AppTheme.primaryColor
                          : _isQualityGood
                              ? AppTheme.successColor
                              : Colors.black87,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_isProcessing)
                          const SizedBox(height: 20, width: 20,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        else
                          Icon(_isQualityGood ? Icons.check_circle : Icons.face,
                              color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                        Text(_guideText,
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity, height: 56,
              child: ElevatedButton.icon(
                onPressed: (_isQualityGood && !_isProcessing) ? _captureFace : null,
                icon: _isProcessing
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Icon(Icons.camera, size: 28),
                label: Text(_isProcessing ? '采集中...' : '采集人脸',
                    style: const TextStyle(fontSize: 18)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isQualityGood ? AppTheme.successColor : Colors.grey,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ),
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
    if (_controller != null) return CameraPreview(_controller!);
    return const SizedBox.shrink();
  }
}

/// 人脸取景框绘制器
class _FaceGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final paint = Paint()
      ..color = Colors.white.withAlpha(128)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    canvas.drawOval(Rect.fromCenter(center: center, width: 240, height: 320), paint);

    final bgPaint = Paint()..color = Colors.black54;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCenter(center: center, width: 246, height: 326));
    canvas.drawPath(path, bgPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
