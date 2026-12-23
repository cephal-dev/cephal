/// Why something of the vault did not open. Never holds a secret, nor a part
/// of one: these go to messages and logs.
enum VaultError {
  /// The passphrase, or the recovery key, is not this vault's.
  wrongKey,

  /// Not what was written: damaged, changed, or put in another place.
  damaged,

  /// Made by a newer version of Cephal.
  newer,

  /// A recovery key with a letter wrong or missing.
  badRecoveryKey,
}

class VaultException implements Exception {
  const VaultException(this.error);

  final VaultError error;

  @override
  String toString() => 'VaultException: ${error.name}';
}
