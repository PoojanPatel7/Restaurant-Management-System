import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// Connects on Flutter Web and authenticates over the initial AUTH frame
/// because browser `WebSocket` APIs do not support custom headers.
Future<WebSocketChannel> connectAuthenticatedWs(
  Uri uri, {
  required String accessToken,
}) async {
  final channel = WebSocketChannel.connect(uri);
  await channel.ready;
  channel.sink.add(jsonEncode({'type': 'AUTH', 'token': accessToken}));
  return channel;
}
