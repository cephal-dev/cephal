/// Why something of the vault did not open. Never holds a secret, nor a part
/// of one: these go to messages and logs.
enum VaultError {
  /// The code, the recovery key or the grant does not open this vault.
  wrongKey,

  /// Not what was written: damaged, changed, or put in another place.
  damaged,

  /// Made by a newer version of Cephal.
  newer,

  /// A recovery key with a letter wrong or missing.
  badRecoveryKey,

  /// This device has not the key of the vault, or no longer.
  keyLost,

  /// Too many wrong codes: to try again later.
  wait,

  /// The system has no keyring, or it is closed: a Linux desktop without
  /// one. The key of the vault is never put anywhere else.
  noKeyring,
}

class VaultException implements Exception {
  const VaultException(this.error);

  final VaultError error;

  @override
  String toString() => 'VaultException: ${error.name}';
}
