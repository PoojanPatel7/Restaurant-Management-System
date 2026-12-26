import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Connects to the cloud staff WebSocket with Bearer header auth (never query params).
Future<WebSocketChannel> connectAuthenticatedWs(
  Uri uri, {
  required String accessToken,
}) async {
  return IOWebSocketChannel.connect(
    uri,
    headers: <String, dynamic>{
      'Authorization': 'Bearer $accessToken',
    },
    pingInterval: const Duration(seconds: 25),
  );
}
