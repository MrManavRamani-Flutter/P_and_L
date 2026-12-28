class Machine {
  static const String tableName = 'machines';
  static const String colUuid = 'machine_uuid';
  static const String colMachineNo = 'machine_no';
  static const String colName = 'name';
  static const String colDefaultHeads = 'default_heads';
  static const String colIsActive = 'is_active';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String machineUuid;
  final String machineNo;
  final String name;
  final int defaultHeads;
  final bool isActive;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const Machine({
    required this.machineUuid,
    required this.machineNo,
    required this.name,
    this.defaultHeads = 12,
    this.isActive = true,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: machineUuid,
        colMachineNo: machineNo,
        colName: name,
        colDefaultHeads: defaultHeads,
        colIsActive: isActive ? 1 : 0,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory Machine.fromMap(Map<String, Object?> m) => Machine(
        machineUuid: m[colUuid] as String,
        machineNo: m[colMachineNo] as String,
        name: m[colName] as String,
        defaultHeads: m[colDefaultHeads] as int,
        isActive: (m[colIsActive] as int) == 1,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}
