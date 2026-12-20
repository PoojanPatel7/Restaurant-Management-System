import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Writes UTF-8 text to a temporary file on native OSes.
Future<String?> writeTempTextFile(String fileName, String content) async {
  Directory targetDir;
  try {
    targetDir = await getTemporaryDirectory();
  } catch (_) {
    targetDir = Directory.systemTemp;
  }
  final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsString(content, flush: true);
  return file.path;
}

/// Writes raw bytes to the system temporary folder on native OSes.
Future<String?> writeTempBytesFile(String fileName, Uint8List bytes) async {
  final file = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
  );
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// Returns whether [path] exists as a local file on native OSes.
Future<bool> localFileExists(String path) => File(path).exists();
