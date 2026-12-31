import 'package:obby_client/obby_client.dart';
import 'package:obby_mobile/data/net/gate.dart';

/// The largest file that the engine encrypts.
const int mostEncryptedBytes = 25 * 1024 * 1024;

/// How much longer that makes a file.
const encryptionLength = 25;
const encryptedEnding = 'obb';

/// What turns the bytes at the address of [file] into the file.
Seal sealOf(EncryptedFile file) {
  final EncryptedFile(:key, :nonce) = file;
  return Seal(
    '$key $nonce',
    mostBytes: mostEncryptedBytes + encryptionLength,
    open: (sealed) {
      try {
        return ObbyClient.decryptFile(sealed, key, nonce);
        // The engine answers a file that somebody changed with an error.
        // ignore: avoid_catching_errors
      } on ArgumentError {
        return null;
      }
    },
  );
}
