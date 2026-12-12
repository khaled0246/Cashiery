/// تشفير الحقول الحساسة + تجزئة (hash) الـPIN.
///
/// - الـPIN يُخزَّن كـPBKDF2-HMAC-SHA256 مع salt عشوائي، ومقارنة زمن ثابت.
/// - الحقول الحساسة (أرقام العملاء/ملاحظات) تُشفَّر بـXOR stream مشتق من مفتاح
///   الجهاز (طبقة بسيطة قابلة للاستبدال بـAES-GCM/flutter_secure_storage في الإنتاج).
///
/// هذه الدوال نقية تمامًا لتسهيل اختبارها.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class CryptoBox {
  static const int defaultIterations = 100000;

  static Uint8List _randomBytes(int n, [Random? rng]) {
    final r = rng ?? Random.secure();
    final out = Uint8List(n);
    for (var i = 0; i < n; i++) {
      out[i] = r.nextInt(256);
    }
    return out;
  }

  /// PBKDF2-HMAC-SHA256 باستخدام SHA256 كـPRF.
  static Uint8List pbkdf2(
    List<int> password,
    List<int> salt, {
    int iterations = defaultIterations,
    int keyLen = 32,
  }) {
    final hmac = Hmac(sha256, password);
    const hLen = 32;
    final blocks = (keyLen / hLen).ceil();
    final out = BytesBuilder();
    for (var block = 1; block <= blocks; block++) {
      var u = Uint8List.fromList([...salt, ..._int32be(block)]);
      var t = Uint8List.fromList(hmac.convert(u).bytes);
      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < hLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.add(t);
    }
    return Uint8List.sublistView(out.toBytes(), 0, keyLen);
  }

  static List<int> _int32be(int v) =>
      [(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

  /// يعيد سجلًا قابلًا للتخزين: iterations.saltB64.hashB64
  static String hashPin(String pin, {int iterations = defaultIterations, Random? rng}) {
    final salt = _randomBytes(16, rng);
    final hash = pbkdf2(utf8.encode(pin), salt, iterations: iterations);
    return '$iterations.${base64Encode(salt)}.${base64Encode(hash)}';
  }

  /// مقارنة زمن ثابت (timing-safe).
  static bool verifyPin(String pin, String stored) {
    final parts = stored.split('.');
    if (parts.length != 3) return false;
    final iterations = int.tryParse(parts[0]) ?? defaultIterations;
    final salt = base64Decode(parts[1]);
    final expected = base64Decode(parts[2]);
    final actual = pbkdf2(utf8.encode(pin), salt, iterations: iterations, keyLen: expected.length);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }

  /// تشفير/فك تشفير متماثل بسيط (XOR keystream من SHA-256 للمفتاح).
  /// يُستخدم فقط في حالة تمكين تشفير الحقول الحساسة، ويُخزَّن الناتج base64.
  static String encryptField(String plain, String key) {
    if (plain.isEmpty) return plain;
    final bytes = utf8.encode(plain);
    final ks = _keystream(key, bytes.length);
    final out = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      out[i] = bytes[i] ^ ks[i];
    }
    return 'enc:${base64Encode(out)}';
  }

  static String decryptField(String stored, String key) {
    if (!stored.startsWith('enc:')) return stored;
    final bytes = base64Decode(stored.substring(4));
    final ks = _keystream(key, bytes.length);
    final out = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      out[i] = bytes[i] ^ ks[i];
    }
    return utf8.decode(out);
  }

  /// keystream = SHA256(key||counter) متكرر
  static Uint8List _keystream(String key, int length) {
    final out = BytesBuilder();
    var counter = 0;
    final keyBytes = utf8.encode(key);
    while (out.length < length) {
      final h = sha256.convert([...keyBytes, ..._int32be(counter)]).bytes;
      out.add(h);
      counter++;
    }
    return Uint8List.sublistView(out.toBytes(), 0, length);
  }

  static String sha256Hex(String input) => sha256.convert(utf8.encode(input)).toString();
}
