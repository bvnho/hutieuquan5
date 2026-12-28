import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

/// Nơi giữ phiên đăng nhập giữa các lần mở app. Không bao giờ giữ mật khẩu.
abstract class LoginVault {
  /// Máy có khóa màn hình (Face ID, vân tay hoặc mã khóa) thì mới cho nhớ đăng nhập.
  Future<bool> canLock();
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();

  /// Hỏi Face ID, vân tay hoặc mã khóa máy.
  Future<bool> unlock();
}

/// Keychain trên iPhone, Keystore trên Android.
class DeviceVault implements LoginVault {
  static const _key = 'login';

  /// Máy không trả lời thì vẫn hiện màn hình đăng nhập, không treo ở logo.
  static const _wait = Duration(seconds: 4);
  final _store = const FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  );
  final _auth = LocalAuthentication();

  @override
  Future<bool> canLock() async {
    try {
      return await _auth.isDeviceSupported().timeout(_wait);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> read() async {
    try {
      return await _store.read(key: _key).timeout(_wait);
    } catch (_) {
      return null; // kho khóa hỏng (vd. chép máy): đăng nhập lại bằng mật khẩu
    }
  }

  @override
  Future<void> write(String value) async {
    try {
      await _store.write(key: _key, value: value);
    } catch (_) {
      return; // không lưu được thì lần sau nhập mật khẩu, không chặn việc đang làm
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _store.delete(key: _key);
    } catch (_) {
      return;
    }
  }

  @override
  Future<bool> unlock() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Mở khóa để vào app của quán',
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Hủ tiếu Quận 5',
            signInHint: 'Vân tay, khuôn mặt hoặc mã khóa máy',
            cancelButton: 'Hủy',
          ),
        ],
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
