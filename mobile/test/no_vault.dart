import 'package:hutieu_mobile/vault.dart';

/// Máy không có kho khóa: màn hình đăng nhập hiện ngay, không gọi plugin.
class NoVault implements LoginVault {
  const NoVault();
  @override
  Future<bool> canLock() async => false;
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String value) async {}
  @override
  Future<void> clear() async {}
  @override
  Future<bool> unlock() async => false;
}
