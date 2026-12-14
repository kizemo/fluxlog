/// LAN synchronisation primitives for FluxLog.
///
/// The library is deliberately split so that upper layers never touch the wire
/// format directly:
///
/// * `src/protocol.dart` — version constants and the JSON wire types.
/// * `src/crypto.dart` — machine codes, PBKDF2 key derivation, AES-256-GCM and
///   HMAC request signing.
/// * `src/discovery.dart` — UDP broadcast probing and the responder side.
/// * `src/transport.dart` — the HTTP server/client pair with sealed bodies and
///   anti-replay protection.
library;

export 'src/crypto.dart';
export 'src/discovery.dart';
export 'src/engine.dart';
export 'src/pairing.dart';
export 'src/peer_store.dart';
export 'src/protocol.dart';
export 'src/transport.dart';
export 'src/transport_base.dart';
export 'src/webdav_seed.dart';
export 'src/webdav_transport.dart';