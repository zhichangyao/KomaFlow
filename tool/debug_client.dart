// Talks to a debug build of the app through its VM service
// (lib/ui/debug/debug_hooks.dart), for automated visual checks.
//
//   dart run tool/debug_client.dart <vm-service-url> snapshot path=/tmp/a.png
//   dart run tool/debug_client.dart <vm-service-url> command cmd=next
//
// <vm-service-url> is the "Dart VM service is listening on http://..." URL.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    print(
      'usage: dart run tool/debug_client.dart <vm-service-url> <snapshot|command> [key=value...]',
    );
    exit(64);
  }
  final http = Uri.parse(args[0]);
  final ws = http.replace(
    scheme: 'ws',
    path: '${http.path.endsWith('/') ? http.path : '${http.path}/'}ws',
  );
  final socket = await WebSocket.connect(ws.toString());
  final replies = socket
      .map((m) => jsonDecode(m as String) as Map<String, Object?>)
      .asBroadcastStream();
  var id = 0;

  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params,
  ) async {
    final myId = '${++id}';
    socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': myId,
        'method': method,
        'params': params,
      }),
    );
    final reply = await replies.firstWhere((r) => r['id'] == myId);
    if (reply['error'] != null) throw Exception(reply['error']);
    return reply['result']! as Map<String, Object?>;
  }

  final vm = await call('getVM', {});
  final isolates = (vm['isolates']! as List).cast<Map<String, Object?>>();
  final main = isolates.firstWhere(
    (i) => i['name'] == 'main',
    orElse: () => isolates.first,
  );

  final params = <String, Object?>{'isolateId': main['id']};
  for (final kv in args.skip(2)) {
    final eq = kv.indexOf('=');
    params[kv.substring(0, eq)] = kv.substring(eq + 1);
  }
  final result = await call('ext.iv.${args[1]}', params);
  result.remove('type');
  print(jsonEncode(result));
  await socket.close();
}
