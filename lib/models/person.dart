// 人员模型: 编号作为唯一ID
class Person {
  final int? id;
  final String name;
  final String idNumber; // 编号 = 全局唯一UID
  final String? faceImagePath; // 存储的人脸照片路径
  final DateTime createdAt;
  final DateTime updatedAt;

  Person({
    this.id,
    required this.name,
    required this.idNumber,
    this.faceImagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'name': name,
        'id_number': idNumber,
        'face_image_path': faceImagePath,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Person.fromMap(Map<String, dynamic> map) => Person(
        id: map['id'] as int?,
        name: map['name'] as String,
        idNumber: map['id_number'] as String,
        faceImagePath: map['face_image_path'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );

  Person copyWith({
    int? id,
    String? name,
    String? idNumber,
    String? faceImagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      Person(
        id: id ?? this.id,
        name: name ?? this.name,
        idNumber: idNumber ?? this.idNumber,
        faceImagePath: faceImagePath ?? this.faceImagePath,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  // 判断是否已采集人脸
  bool get hasFace => faceImagePath != null && faceImagePath!.isNotEmpty;

  @override
  String toString() => 'Person($id, $name, $idNumber, hasFace: $hasFace)';
}
