import 'package:obby_client/types.dart';

const theirNumber = 'A1B2 C3D4 E5F6 0718 293A 4B5C 6D7E 8F90';
const ourNumber = '9C8B 7A69 5847 3625 1403 F2E1 D0CF BEAD';
const oldNumber = '0F1E 2D3C 4B5A 6978 8796 A5B4 C3D2 E1F0';

const Map<String, EncryptionState> encryptionStates = {
  'none': EncryptionStateNone(),
  'negotiating': EncryptionStateNegotiating(),
  'offered': EncryptionStateOfferReceived(),
  'unverified': EncryptionStateEstablished(verified: false, peerClosed: false),
  'verified': EncryptionStateEstablished(verified: true, peerClosed: false),
  'closed': EncryptionStateEstablished(verified: false, peerClosed: true),
  'changed': EncryptionStateKeyChanged(previousSafetyNumber: oldNumber),
  'stopped': EncryptionStateStopped(reason: EncryptionProblem.sessionLost),
};
