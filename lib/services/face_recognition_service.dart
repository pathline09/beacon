import 'dart:async';
import 'dart:io' show File, Platform;
import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:face_detection_tflite/face_detection_tflite.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 相机初始化结果
class CameraInitResult {
  final int cameraId;
  final CameraDescription camera;
  final Size previewSize;
  final bool success;
  final String? errorDetail;

  CameraInitResult({
    required this.cameraId,
    required this.camera,
    required this.previewSize,
    required this.success,
    this.errorDetail,
  });
}

/// 人脸识别与相机管理服务
/// Windows: 直接使用 CameraPlatform.instance 底层 API（参考 camera_windows example）
/// 非 Windows: 使用 CameraController 封装 + 帧流
class FaceRecognitionService {
  static final FaceRecognitionService _instance = FaceRecognitionService._internal();
  factory FaceRecognitionService() => _instance;
  FaceRecognitionService._internal();

  // 非 Windows 用
  CameraController? _cameraController;

  // Windows 用（直接 CameraPlatform）
  int _cameraId = -1;
  bool _cameraInitialized = false;
  StreamSubscription<CameraErrorEvent>? _errorSubscription;
  StreamSubscription<CameraClosingEvent>? _closingSubscription;
  Size? _previewSize;

  FaceDetector? _faceDetector;
  bool _isInitialized = false;
  bool _isDetecting = false;

  CameraController? get cameraController => _cameraController;
  bool get isInitialized => _isInitialized;
  bool get isDetecting => _isDetecting;
  FaceDetector? get faceDetector => _faceDetector;
  int get cameraId => _cameraId;
  bool get cameraInitialized => _cameraInitialized;
  Size? get previewSize => _previewSize;

  /// 是否在 Windows 桌面平台
  static bool get isWindows => Platform.isWindows;

  /// 初始化人脸检测器
  Future<void> initFaceDetector() async {
    if (_isInitialized) return;
    _faceDetector = await FaceDetector.create(
      model: isWindows ? FaceDetectionModel.shortRange : FaceDetectionModel.backCamera,
    );
    _isInitialized = true;
  }

  /// 请求相机权限
  Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    if (status.isGranted) return true;
    if (status.isDenied) {
      final retryStatus = await Permission.camera.request();
      return retryStatus.isGranted;
    }
    return false;
  }

  // ────────────────────────────────────────────
  // Windows: 严格参照 camera_windows example 实现
  // ────────────────────────────────────────────

  /// 创建相机（Windows 第1步）
  Future<int> createCameraWindows(
    CameraDescription camera, {
    ResolutionPreset resolutionPreset = ResolutionPreset.low,
    bool enableAudio = false,
  }) async {
    // 先清理可能残留的上次相机（hot restart 等异常退出的情况）
    await _cleanupStaleCameraWindows();
    // 确保当前实例的相机已释放
    await _disposeCameraWindows();

    final id = await CameraPlatform.instance.createCameraWithSettings(
      camera,
      MediaSettings(
        resolutionPreset: resolutionPreset,
        enableAudio: enableAudio,
      ),
    );
    _cameraId = id;

    // 持久化，避免异常退出时泄漏 MF 设备
    _persistCameraId(id);

    // 监听错误
    _errorSubscription = CameraPlatform.instance
        .onCameraError(id)
        .listen(_onCameraError);

    // 监听关闭
    _closingSubscription = CameraPlatform.instance
        .onCameraClosing(id)
        .listen(_onCameraClosing);

    return id;
  }

  void _onCameraError(CameraErrorEvent event) {
    debugPrint('[Camera] 错误: ${event.description}');
  }

  void _onCameraClosing(CameraClosingEvent event) {
    debugPrint('[Camera] 摄像头关闭中...');
  }

  /// 初始化相机预览（Windows 第2步）
  Future<CameraInitResult> initializeCameraWindows({
    CameraDescription? camera,
    ResolutionPreset resolutionPreset = ResolutionPreset.low,
  }) async {
    // 第1步：创建
    final cam = camera ?? (await availableCameras()).first;

    int id;
    try {
      id = await createCameraWindows(cam, resolutionPreset: resolutionPreset);
    } on CameraException catch (e) {
      return CameraInitResult(
        cameraId: -1, camera: cam, previewSize: Size.zero,
        success: false, errorDetail: 'createCamera: ${e.code}: ${e.description}',
      );
    }

    // 第2步：初始化 — 等待 CameraInitializedEvent
    try {
      final initializedFuture = CameraPlatform.instance
          .onCameraInitialized(id)
          .first;

      await CameraPlatform.instance.initializeCamera(id);

      final event = await initializedFuture;
      _previewSize = Size(event.previewWidth, event.previewHeight);
      _cameraInitialized = true;

      return CameraInitResult(
        cameraId: id, camera: cam, previewSize: _previewSize!,
        success: true,
      );
    } on CameraException catch (e) {
      _disposeCameraWindows();
      return CameraInitResult(
        cameraId: -1, camera: cam, previewSize: Size.zero,
        success: false, errorDetail: 'initialize: ${e.code}: ${e.description}',
      );
    } catch (e) {
      _disposeCameraWindows();
      return CameraInitResult(
        cameraId: -1, camera: cam, previewSize: Size.zero,
        success: false, errorDetail: '$e',
      );
    }
  }

  /// 构建预览 Widget（Windows）
  Widget buildPreviewWindows() {
    return CameraPlatform.instance.buildPreview(_cameraId);
  }

  /// Windows 拍照
  Future<XFile?> takePictureWindows() async {
    if (!_cameraInitialized || _cameraId < 0) return null;
    try {
      return await CameraPlatform.instance.takePicture(_cameraId);
    } catch (e) {
      debugPrint('[Camera] takePicture 失败: $e');
      return null;
    }
  }

  /// 释放 Windows 相机（带超时保护，避免 Media Foundation dispose 卡死）
  Future<void> _disposeCameraWindows() async {
    _errorSubscription?.cancel();
    _errorSubscription = null;
    _closingSubscription?.cancel();
    _closingSubscription = null;
    final id = _cameraId;
    _cameraId = -1;
    _cameraInitialized = false;
    _previewSize = null;
    if (id >= 0) {
      try {
        await CameraPlatform.instance.dispose(id).timeout(
          const Duration(seconds: 3),
          onTimeout: () => debugPrint('[Camera] dispose($id) 超时，跳过'),
        );
      } catch (_) {}
      _clearPersistedCameraId();
    }
  }

  static const _prefKeyCameraId = 'windows_camera_id';

  /// 持久化相机 ID（防止 hot restart 后 MF 设备泄漏）
  void _persistCameraId(int id) {
    SharedPreferences.getInstance().then((prefs) {
      prefs.setInt(_prefKeyCameraId, id);
    });
  }

  /// 清除持久化的相机 ID
  void _clearPersistedCameraId() {
    SharedPreferences.getInstance().then((prefs) {
      prefs.remove(_prefKeyCameraId);
    });
  }

  /// 清理上次异常退出（hot restart / 崩溃）残留的 MF 设备
  Future<void> _cleanupStaleCameraWindows() async {
    final prefs = await SharedPreferences.getInstance();
    final staleId = prefs.getInt(_prefKeyCameraId);
    if (staleId != null && staleId >= 0) {
      debugPrint('[Camera] 发现残留设备 id=$staleId，尝试清理...');
      try {
        await CameraPlatform.instance.dispose(staleId).timeout(
          const Duration(seconds: 2),
          onTimeout: () => debugPrint('[Camera] 残留 dispose($staleId) 超时'),
        );
      } catch (_) {}
      prefs.remove(_prefKeyCameraId);
    }
  }

  /// 遍历所有摄像头×分辨率，返回第一个成功的。
  /// 从 high 开始（例：该分辨率在你的设备上有效），逐级向上下扩展。
  /// 每次失败不 dispose（dispose 触发 Media Foundation 关闭，很慢），
  /// 继续用同一个 CameraPlatform 实例重试不同分辨率。
  Future<CameraInitResult> autoInitCameraWindows() async {
    final allCameras = await availableCameras();
    if (allCameras.isEmpty) {
      return CameraInitResult(
        cameraId: -1,
        camera: const CameraDescription(
          name: 'none',
          lensDirection: CameraLensDirection.front,
          sensorOrientation: 0,
        ),
        previewSize: Size.zero,
        success: false,
        errorDetail: '没有检测到任何摄像头设备',
      );
    }

    // 从 high 开始，再试上行（veryHigh...），最后降级（medium, low）
    const resPresets = [
      ResolutionPreset.high,
      ResolutionPreset.veryHigh,
      ResolutionPreset.ultraHigh,
      ResolutionPreset.max,
      ResolutionPreset.medium,
      ResolutionPreset.low,
    ];

    // 排序：排除红外
    final cameras = List<CameraDescription>.from(allCameras);
    cameras.sort((a, b) => _cameraScore(b).compareTo(_cameraScore(a)));

    final debugLines = <String>['===== 摄像头×分辨率自动检测 ====='];
    debugLines.add('共发现 ${cameras.length} 个设备');
    for (final c in cameras) {
      debugLines.add('  [${_cameraScore(c)}] ${c.name}');
    }

    CameraInitResult? lastFailure;
    String? lastDeviceId; // 追踪上一次创建的是哪个物理设备

    for (int i = 0; i < cameras.length; i++) {
      final cam = cameras[i];
      for (int j = 0; j < resPresets.length; j++) {
        final res = resPresets[j];
        debugPrint('[Camera Auto] ${i + 1}/${cameras.length}:${j + 1}/${resPresets.length} ${cam.name} @ ${res.name}');

        // 同设备换分辨率不需要 dispose（可能是分辨率不兼容，直接重试设备不会冲突），
        // 换设备时才需要 dispose 上一个
        if (lastDeviceId != null && lastDeviceId != cam.name) {
          await _disposeCameraWindows();
        }
        lastDeviceId = cam.name;

        final result = await initializeCameraWindows(
          camera: cam,
          resolutionPreset: res,
        );

        if (result.success) {
          debugLines.add('✅ 选中: ${cam.name} @ ${res.name}');
          debugPrint(debugLines.join('\n'));
          return result;
        } else {
          debugLines.add('❌ ${cam.name} @ ${res.name}: ${result.errorDetail}');
          lastFailure = result;
        }
      }
    }

    debugLines.add('❌ 所有组合都失败了');
    debugPrint(debugLines.join('\n'));

    return CameraInitResult(
      cameraId: -1,
      camera: lastFailure?.camera ?? cameras.first,
      previewSize: Size.zero,
      success: false,
      errorDetail: debugLines.join('\n'),
    );
  }

  static int _cameraScore(CameraDescription c) {
    if (!isWindows) return 0;
    final name = c.name.toLowerCase();
    int s = 0;
    if (name.contains('ir camera') || name.contains('infrared')) s -= 1000;
    if (name.contains('action') || name.contains('osmo')) s -= 1000;
    if (name.contains('integrated') && !name.contains('ir')) s += 100;
    if (name.contains('ivcam') || name.contains('epoccam')) s += 50;
    return s;
  }

  // ────────────────────────────────────────────
  // 非 Windows: CameraController 封装
  // ────────────────────────────────────────────

  /// 初始化相机（前置 + 帧流）
  Future<CameraController?> initCameraMobile() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return null;

      final frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      _cameraController = CameraController(
        frontCamera,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await _cameraController!.initialize();
      return _cameraController;
    } catch (e) {
      debugPrint('[FaceRecognition] initCamera 失败: $e');
      return null;
    }
  }

  // ────────────────────────────────────────────
  // 共用 API
  // ────────────────────────────────────────────

  /// 从 CameraImage 流中检测人脸
  Future<List<DetectedFace>> detectFacesFromCameraImage(CameraImage image) async {
    if (_faceDetector == null || _isDetecting) return [];
    _isDetecting = true;
    try {
      final bytes = _cameraImageToBytes(image);
      if (bytes == null) return [];
      final faces = await _faceDetector!.detectFacesFromBytes(
        bytes,
        mode: FaceDetectionMode.full,
      );
      return faces.map((f) => DetectedFace(face: f, imageBytes: bytes)).toList();
    } catch (e) {
      return [];
    } finally {
      _isDetecting = false;
    }
  }

  /// 从文件路径检测人脸
  Future<List<DetectedFace>> detectFacesFromFile(String filePath) async {
    if (_faceDetector == null) {
      debugPrint('[DetectFromFile] faceDetector 为空');
      return [];
    }
    try {
      final fileBytes = await _readFileBytes(filePath);
      debugPrint('[DetectFromFile] 文件大小: ${fileBytes.length} bytes');
      final faces = await _faceDetector!.detectFacesFromBytes(
        fileBytes,
        mode: FaceDetectionMode.full,
      );
      debugPrint('[DetectFromFile] 检测到 ${faces.length} 张人脸');
      return faces.map((f) => DetectedFace(face: f, imageBytes: fileBytes)).toList();
    } catch (e) {
      debugPrint('[DetectFromFile] 失败: $e');
      return [];
    }
  }

  /// 提取人脸嵌入向量（192维）
  Future<Float32List?> getFaceEmbedding(DetectedFace detectedFace) async {
    if (_faceDetector == null) {
      debugPrint('[FaceEmbedding] faceDetector 为空');
      return null;
    }
    try {
      debugPrint('[FaceEmbedding] 开始提取, face boundingBox=${detectedFace.face.boundingBox}');
      final embedding = await _faceDetector!.getFaceEmbedding(
        detectedFace.face,
        detectedFace.imageBytes,
      ).timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          debugPrint('[FaceEmbedding] ⚠ 提取超时(10s)');
          throw TimeoutException('getFaceEmbedding 超时');
        },
      );
      debugPrint('[FaceEmbedding] 成功, 维度=${embedding.length}');
      return embedding;
    } catch (e) {
      debugPrint('[FaceEmbedding] 失败: $e');
      return null;
    }
  }

  /// 比较两个嵌入向量的余弦相似度
  static double compareEmbeddings(Float32List a, Float32List b) {
    return FaceDetector.compareFaces(a, b);
  }

  /// 评估人脸质量
  FaceQuality assessFaceQuality(Face face) {
    final quality = FaceQuality();
    final bb = face.boundingBox;
    final faceArea = bb.width * bb.height;

    // 桌面摄像头和手机摄像头的坐标系统不同，放宽阈值
    final double minArea = isWindows ? 0.02 : 0.05;
    final double centerXMin = isWindows ? 0.15 : 0.3;
    final double centerXMax = isWindows ? 0.85 : 0.7;
    final double centerYMin = isWindows ? 0.1 : 0.2;
    final double centerYMax = isWindows ? 0.9 : 0.8;

    if (faceArea < minArea) quality.issues.add('请靠近摄像头');
    if (bb.center.x < centerXMin || bb.center.x > centerXMax) quality.issues.add('请居中面对摄像头');
    if (bb.center.y < centerYMin || bb.center.y > centerYMax) quality.issues.add('请调整上下位置');
    final ratio = bb.width / bb.height;
    if (ratio < 0.5 || ratio > 1.5) quality.issues.add('请正对摄像头');
    quality.isQualified = quality.issues.isEmpty;
    return quality;
  }

  /// 拍照并检测人脸（Windows 轮询用）
  Future<List<DetectedFace>> takePictureForDetectionWindows() async {
    if (_faceDetector == null || _isDetecting) return [];
    _isDetecting = true;
    try {
      final xfile = await takePictureWindows();
      if (xfile == null) return [];
      return await detectFacesFromFile(xfile.path);
    } catch (e) {
      return [];
    } finally {
      _isDetecting = false;
    }
  }

  /// 拍照并检测人脸（非 Windows 用 CameraController）
  Future<List<DetectedFace>> takePictureForDetection(CameraController controller) async {
    if (_faceDetector == null || _isDetecting) return [];
    _isDetecting = true;
    try {
      final photo = await controller.takePicture();
      return await detectFacesFromFile(photo.path);
    } catch (e) {
      return [];
    } finally {
      _isDetecting = false;
    }
  }

  Uint8List? _cameraImageToBytes(CameraImage image) {
    try {
      return Uint8List.fromList(image.planes[0].bytes);
    } catch (e) {
      return null;
    }
  }

  Future<Uint8List> _readFileBytes(String path) async {
    final file = File(path);
    return await file.readAsBytes();
  }

  /// 释放所有资源
  Future<void> dispose() async {
    await disposeCamera();
    await disposeFaceDetector();
  }

  Future<void> disposeCamera() async {
    if (isWindows) {
      await _disposeCameraWindows();
    }
    if (_cameraController != null) {
      await _cameraController!.dispose();
      _cameraController = null;
    }
  }

  Future<void> disposeFaceDetector() async {
    if (_faceDetector != null) {
      await _faceDetector!.dispose();
      _faceDetector = null;
      _isInitialized = false;
    }
  }
}

/// 包装检测到的 Face
class DetectedFace {
  final Face face;
  final Uint8List imageBytes;
  DetectedFace({required this.face, required this.imageBytes});
}

/// 人脸质量评估结果
class FaceQuality {
  bool isQualified = true;
  final List<String> issues = [];
}
