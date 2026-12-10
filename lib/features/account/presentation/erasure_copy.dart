/// Outcome messages for erasing this device's data and deleting the
/// account. Each one says only what was confirmed.
abstract final class ErasureCopy {
  static const String erased = 'Data on this device erased.';

  static const String eraseFailed =
      "Couldn't confirm that the data on this device was erased. Try again, "
      'or restart Billfern if this keeps happening.';

  static const String accountDeleted = 'Your account was deleted.';

  /// The server deleted the account; its local file is still to be erased.
  static const String accountDeletedLocalPending =
      "Your account was deleted. Billfern couldn't remove its data from "
      'this device yet and will try again the next time it opens. That data '
      'stays hidden until then.';

  static String accountNotDeleted(String reason) =>
      'Account not deleted. $reason';
}
