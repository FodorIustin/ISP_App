import 'dart:io';

/// Whether this phone can reach the internet at all: tries to connect to the server
/// the map's numbers come from (no data is sent).
Future<bool> hasInternet() async {
  try {
    final socket = await Socket.connect('firestore.googleapis.com', 443,
        timeout: const Duration(seconds: 4));
    socket.destroy();
    return true;
  } on Object {
    return false;
  }
}
