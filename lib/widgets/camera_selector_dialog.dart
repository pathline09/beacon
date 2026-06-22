import 'package:flutter/material.dart';
import 'package:camera/camera.dart';

/// 摄像头选择器对话框
class CameraSelectorDialog extends StatelessWidget {
  final List<CameraDescription> cameras;
  final String? debugInfo;

  const CameraSelectorDialog({
    super.key,
    required this.cameras,
    this.debugInfo,
  });

  /// 弹出选择器，返回用户选择的摄像头，取消返回 null
  static Future<CameraDescription?> show(
    BuildContext context,
    List<CameraDescription> cameras, {
    String? debugInfo,
  }) {
    return showDialog<CameraDescription>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CameraSelectorDialog(
        cameras: cameras,
        debugInfo: debugInfo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.camera_alt, color: Colors.blue),
          SizedBox(width: 8),
          Text('选择摄像头'),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '自动初始化失败，请手动选择摄像头：',
              style: TextStyle(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            if (debugInfo != null && debugInfo!.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.shade200),
                ),
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  child: Text(
                    debugInfo!,
                    style: const TextStyle(fontSize: 10, fontFamily: 'monospace'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: cameras.length,
                itemBuilder: (context, index) {
                  final cam = cameras[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Colors.blue.shade50,
                        child: Icon(Icons.videocam, color: Colors.blue.shade700),
                      ),
                      title: Text(cam.name, style: const TextStyle(fontSize: 14)),
                      subtitle: Text(
                        'lens: ${cam.lensDirection.name}, '
                        'orientation: ${cam.sensorOrientation}°',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(context, cam),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    );
  }
}
