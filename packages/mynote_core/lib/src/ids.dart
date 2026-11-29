import 'dart:math';

/// Identifier of an object in the document graph.
typedef ObjectId = String;

/// Identifier of an editing actor (device or session).
typedef ActorId = String;

const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
final Random _secure = Random.secure();

/// Returns a new random 26-character Crockford base32 identifier carrying
/// 128 random bits.
ObjectId newObjectId({Random? random}) {
  final r = random ?? _secure;
  final buf = StringBuffer();
  // 26 symbols * 5 bits = 130 bits; the first symbol holds only 3 bits.
  buf.write(_alphabet[r.nextInt(8)]);
  for (var i = 1; i < 26; i++) {
    buf.write(_alphabet[r.nextInt(32)]);
  }
  return buf.toString();
}

/// Returns a new random actor identifier, in the same format as
/// [newObjectId].
ActorId newActorId({Random? random}) => newObjectId(random: random);
