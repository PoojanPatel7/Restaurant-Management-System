import 'dart:typed_data';

/// Browser builds cannot write directly to a temp filesystem path.
Future<String?> writeTempTextFile(String fileName, String content) async =>
    null;

Future<String?> writeTempBytesFile(String fileName, Uint8List bytes) async =>
    null;

Future<bool> localFileExists(String path) async => false;
