import 'package:flutter/services.dart';

/// Dart wrapper for the TeasyPay Android SDK ([MethodChannel] `teasypay/sdk`).
///
/// Android-only: other platforms will throw [MissingPluginException] if invoked.
class TeasyPay {
  TeasyPay._();

  static const MethodChannel _channel = MethodChannel('teasypay/sdk');
  static const MethodChannel _progressChannel = MethodChannel('teasypay/sdk_progress');

  /// Receives step messages during [downloadProfile]. Call once (e.g. in `main`).
  static void listenProfileDownloadProgress(void Function(String message) onProgress) {
    _progressChannel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        onProgress(call.arguments as String? ?? '');
      }
    });
  }

  /// Initialize the SDK. Pass `topwise`, `blumen`, or `urovo`.
  /// Call once at app start (after optional [listenProfileDownloadProgress]).
  static Future<bool> init(String device) async {
    try {
      return await _channel.invokeMethod<bool>('init', {'device': device}) ?? false;
    } on PlatformException catch (e) {
      throw TeasyPayException(e.code, e.message ?? 'Init failed');
    }
  }

  /// Urovo only — opens All-Files-Access settings if needed.
  /// Returns `true` if already granted; `false` if the user was sent to Settings.
  static Future<bool> ensureUrovoStorage() async =>
      await _channel.invokeMethod<bool>('ensureUrovoStorage') ?? false;

  /// 8-step key exchange + parameter download (operator passcode from TeasyPay ops).
  static Future<bool> downloadProfile(String passcode) async {
    try {
      return await _channel.invokeMethod<bool>('downloadProfile', {'passcode': passcode}) ?? false;
    } on PlatformException catch (e) {
      throw TeasyPayException(e.code, e.message ?? 'Profile download failed');
    }
  }

  /// Launches the native full-screen transaction flow. Amount is in Naira.
  static Future<TxnResult> startTransaction(double amountNaira) async {
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>(
        'startTransaction',
        {'amount': amountNaira},
      );
      return TxnResult.fromMap(m ?? {});
    } on PlatformException catch (e) {
      throw TeasyPayException(e.code, e.message ?? 'Transaction failed');
    }
  }

  static Future<List<Map<String, dynamic>>> getTransactions() async {
    final list = await _channel.invokeListMethod<dynamic>('getTransactions') ?? const [];
    return list
        .cast<Map<dynamic, dynamic>>()
        .map((m) => m.cast<String, dynamic>())
        .toList();
  }

  static Future<Map<String, dynamic>> getTerminalInfo() async =>
      (await _channel.invokeMapMethod<String, dynamic>('getTerminalInfo')) ?? {};

  static Future<void> setAutoPrintEnabled(bool enabled) async {
    await _channel.invokeMethod('setAutoPrintEnabled', {'enabled': enabled});
  }
}

class TxnResult {
  final bool approved;
  final String responseCode;
  final String responseMessage;
  final String rrn;
  final String authCode;
  final String? transactionDate;
  final String? stan;
  final String? maskedPan;

  TxnResult({
    required this.approved,
    required this.responseCode,
    required this.responseMessage,
    required this.rrn,
    required this.authCode,
    this.transactionDate,
    this.stan,
    this.maskedPan,
  });

  factory TxnResult.fromMap(Map<String, dynamic> m) => TxnResult(
        approved: m['approved'] as bool? ?? false,
        responseCode: m['responseCode'] as String? ?? '',
        responseMessage: m['responseMessage'] as String? ?? '',
        rrn: m['rrn'] as String? ?? '',
        authCode: m['authCode'] as String? ?? '',
        transactionDate: m['transactionDate'] as String?,
        stan: m['stan'] as String?,
        maskedPan: m['maskedPan'] as String?,
      );
}

class TeasyPayException implements Exception {
  final String code;
  final String message;

  TeasyPayException(this.code, this.message);

  @override
  String toString() => 'TeasyPayException($code): $message';
}
