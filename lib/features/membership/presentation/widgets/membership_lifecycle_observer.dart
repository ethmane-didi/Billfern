import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../profile/presentation/providers/profile_providers.dart';
import '../providers/membership_providers.dart';

/// Keeps the membership controller alive for the whole app and refreshes
/// it when the app returns to the foreground. Shows nothing. Inert while
/// purchases are unavailable (every build until M3).
class MembershipLifecycleObserver extends ConsumerStatefulWidget {
  const MembershipLifecycleObserver({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MembershipLifecycleObserver> createState() =>
      _MembershipLifecycleObserverState();
}

class _MembershipLifecycleObserverState
    extends ConsumerState<MembershipLifecycleObserver> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onResume: () {
        ref.read(membershipProvider.notifier).onResume();
        // The account's display name too (M3; inert without an account).
        ref.read(profileProvider.notifier).onResume();
      },
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Listening (not watching) keeps the controller alive without
    // rebuilding the app when the membership changes.
    ref.listen(membershipProvider, (_, _) {});
    ref.listen(profileProvider, (_, _) {});
    return widget.child;
  }
}
