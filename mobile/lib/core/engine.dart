import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _Create = Pointer<Void> Function();
typedef _Text = Pointer<Utf8> Function();
typedef _DestroyC = Void Function(Pointer<Void>);
typedef _Destroy = void Function(Pointer<Void>);
typedef _Call = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);
typedef _FlushC = Int32 Function(Pointer<Void>);
typedef _Flush = int Function(Pointer<Void>);
typedef _FreeC = Void Function(Pointer<Utf8>);
typedef _Free = void Function(Pointer<Utf8>);

class EngineException implements Exception {
  final String code;
  final String message;
  const EngineException(this.code, this.message);
  @override
  String toString() => message;
}

/// The C++ timeline engine. Every edit in the app is one JSON command here.
class CutvexEngine {
  CutvexEngine() : _handle = _lib.create() {
    if (_handle == nullptr) {
      throw const EngineException('INTERNAL', 'The editing engine could not start');
    }
  }

  static final _lib = _Library();

  /// Every command as a tool description for the AI Agent.
  static List<dynamic> tools() {
    final out = _lib.schema();
    final v = jsonDecode(out.toDartString()) as List<dynamic>;
    _lib.free(out);
    return v;
  }

  Pointer<Void> _handle;

  /// Attaches a draft file: loads it if it exists and auto-saves every change.
  Map<String, dynamic> open(String path) => _call(_lib.open, path);

  Map<String, dynamic> run(String command, [Map<String, Object?> params = const {}]) =>
      _call(_lib.execute, jsonEncode({'command': command, 'params': params}));

  /// Blocks until everything is safely on disk.
  bool flush() => _handle != nullptr && _lib.flush(_handle) == 1;

  void close() {
    if (_handle == nullptr) return;
    _lib.destroy(_handle);
    _handle = nullptr;
  }

  Map<String, dynamic> _call(_Call f, String text) {
    if (_handle == nullptr) throw const EngineException('CLOSED', 'The project is closed');
    final arg = text.toNativeUtf8();
    final Map<String, dynamic> reply;
    try {
      final out = f(_handle, arg);
      reply = jsonDecode(out.toDartString()) as Map<String, dynamic>;
      _lib.free(out);
    } finally {
      malloc.free(arg);
    }
    if (reply['ok'] != true) {
      final e = reply['error'] as Map<String, dynamic>;
      throw EngineException(e['code'] as String, e['message'] as String);
    }
    return reply['result'] as Map<String, dynamic>;
  }
}

class _Library {
  _Library() : _l = DynamicLibrary.open(Platform.environment['CUTVEX_LIB'] ?? 'libcutvex.so');
  final DynamicLibrary _l;
  late final create = _l.lookupFunction<_Create, _Create>('cutvex_create');
  late final schema = _l.lookupFunction<_Text, _Text>('cutvex_tool_schema');
  late final destroy = _l.lookupFunction<_DestroyC, _Destroy>('cutvex_destroy');
  late final open = _l.lookupFunction<_Call, _Call>('cutvex_open');
  late final execute = _l.lookupFunction<_Call, _Call>('cutvex_execute');
  late final flush = _l.lookupFunction<_FlushC, _Flush>('cutvex_flush');
  late final free = _l.lookupFunction<_FreeC, _Free>('cutvex_free');
}
