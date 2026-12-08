import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/data/local_store.dart';
import '../../../../shared/providers/clock_provider.dart';
import '../../../../shared/providers/local_store_providers.dart';
import '../../../../shared/providers/subscription_providers.dart';
import '../../../sync/presentation/providers/sync_providers.dart';
import '../../data/membership_cache_repository.dart';
import '../../data/purchase_preview.dart';
import '../../data/purchase_provider.dart';
import '../../domain/feature_access.dart';
import '../../domain/membership.dart';
import '../../domain/membership_policy.dart';
import '../../domain/subscription_limit.dart';

/// The purchase system: the labelled development preview when requested
/// (`BILLFERN_PURCHASE_PREVIEW`, never in release builds), else RevenueCat
/// when configured ([storePurchaseProviderProvider]), else
/// [UnavailablePurchaseProvider] (nobody is Pro, nothing can be bought).
/// Tests override it with a fake.
final purchaseProviderProvider = Provider<PurchaseProvider>(
  (ref) =>
      PreviewPurchaseProvider.fromEnvironment() ??
      ref.watch(storePurchaseProviderProvider) ??
      const UnavailablePurchaseProvider(),
);

/// The RevenueCat provider, when this build is configured for it (`main`
/// overrides it on iOS and Android with a valid public key; see
/// `RevenueCatConfig`). `null` by default: tests, desktop and builds
/// without keys have no purchases.
final storePurchaseProviderProvider = Provider<PurchaseProvider?>(
  (ref) => null,
);

/// Creates the one-shot timer for the next membership check (M4). Tests
/// override it to fire checks without waiting.
typedef MembershipTimerFactory = Timer Function(
  Duration delay,
  void Function() callback,
);

final membershipTimerFactoryProvider = Provider<MembershipTimerFactory>(
  (ref) => Timer.new,
);

/// A development-only membership, from
/// `--dart-define=BILLFERN_PRO_OVERRIDE=pro|free|expired|unknown`. Always
/// `null` in release builds, so it can never grant Pro to customers.
final membershipDebugOverrideProvider = Provider<MembershipState?>(
  (ref) => MembershipDebugOverride.fromEnvironment(),
);

/// Parses the development override.
abstract final class MembershipDebugOverride {
  static const String _value = String.fromEnvironment('BILLFERN_PRO_OVERRIDE');

  static MembershipState? fromEnvironment() =>
      kReleaseMode ? null : parse(_value);

  /// [raw] as a membership, or `null` when empty or unknown.
  static MembershipState? parse(String raw) => switch (raw) {
    'pro' => const ProMembership(
      source: MembershipSource.confirmed,
      period: BillingPeriod.yearly,
      expiresAt: null,
      willRenew: true,
    ),
    'free' => const FreeMembership(FreeReason.neverPurchased),
    'expired' => const FreeMembership(FreeReason.expired),
    'unknown' => const UnknownMembership(UnknownReason.neverVerified),
    _ => null,
  };
}

/// Serializes every purchase-provider call (identity changes, refreshes,
/// purchases, restores) across identities, so an identity switch can't
/// interleave with work for the previous identity.
class MembershipOperationQueue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

final membershipOperationQueueProvider = Provider<MembershipOperationQueue>(
  (ref) => MembershipOperationQueue(),
);

/// The active identity's membership and purchase activity.
@immutable
class MembershipView {
  const MembershipView({
    required this.membership,
    this.activity = PurchaseActivity.idle,
    this.verification = VerificationStatus.idle,
    this.lastFailure,
    this.purchasesAvailable = true,
    this.isDevelopmentPreview = false,
    this.environment = BillingEnvironment.unavailable,
    this.requiresSignIn = false,
  });

  final MembershipState membership;
  final PurchaseActivity activity;

  /// Whether the last attempt to reach the provider is running or failed.
  final VerificationStatus verification;

  /// Why the last verification failed, if it did.
  final PurchaseFailure? lastFailure;

  /// False when this build can't make purchases.
  final bool purchasesAvailable;

  /// True when the membership or the purchase provider is a development
  /// simulation (`BILLFERN_PRO_OVERRIDE` or `BILLFERN_PURCHASE_PREVIEW`,
  /// both ignored in release builds). The UI labels it as such.
  final bool isDevelopmentPreview;

  /// The billing system behind the purchase actions (labelled in the UI
  /// unless it is the real store).
  final BillingEnvironment environment;

  /// True for a guest when Billfern Pro needs a Billfern account: buying
  /// and restoring start with signing in (section 9.5, M3).
  final bool requiresSignIn;

  MembershipView copyWith({
    MembershipState? membership,
    PurchaseActivity? activity,
    VerificationStatus? verification,
    PurchaseFailure? lastFailure,
    bool clearFailure = false,
  }) => MembershipView(
    membership: membership ?? this.membership,
    activity: activity ?? this.activity,
    verification: verification ?? this.verification,
    lastFailure: clearFailure ? null : (lastFailure ?? this.lastFailure),
    purchasesAvailable: purchasesAvailable,
    isDevelopmentPreview: isDevelopmentPreview,
    environment: environment,
    requiresSignIn: requiresSignIn,
  );

  @override
  bool operator ==(Object other) =>
      other is MembershipView &&
      other.membership == membership &&
      other.activity == activity &&
      other.verification == verification &&
      other.lastFailure == lastFailure &&
      other.purchasesAvailable == purchasesAvailable &&
      other.isDevelopmentPreview == isDevelopmentPreview &&
      other.environment == environment &&
      other.requiresSignIn == requiresSignIn;

  @override
  int get hashCode => Object.hash(
    membership,
    activity,
    verification,
    lastFailure,
    purchasesAvailable,
    isDevelopmentPreview,
    environment,
    requiresSignIn,
  );

  @override
  String toString() => 'MembershipView($membership, $activity, $verification)';
}

/// The one authoritative membership of the active identity (Phase 8
/// specification, section 9).
///
/// - Follows `activeLocalStoreProvider`: every identity change rebuilds
///   it, increments the generation, starts from **that identity's own**
///   stored verification (never the previous identity's state), then
///   identifies with the provider and refreshes, serialized through
///   [MembershipOperationQueue].
/// - Every answer is checked against the generation it was asked for;
///   stale answers are dropped, never stored or shown.
/// - Purchases and restores change [MembershipView.activity]; only a
///   verified active `pro` entitlement makes the membership Pro. A pending
///   purchase never unlocks Pro and a cancelled store sheet never changes
///   the membership.
/// - When the provider can't be reached, [MembershipPolicy.fromCache]
///   applies (cached, offline grace, unknown).
/// - Refreshes on start-up, identity changes, [onResume], connectivity
///   returning, and provider updates. Without a provider (every build
///   until M3) it is Free with no listeners.
/// - Time passes while the app stays open (M4): one timer waits for the
///   next boundary of the stored verification
///   ([MembershipPolicy.nextChange]). A fresh confirmation becomes cached
///   after [MembershipPolicy.freshness] (no request); when the paid period
///   ends the provider is asked once, and if it can't answer the offline
///   grace applies; when grace ends it is "verification needed". The timer
///   belongs to one generation and is cancelled on every rebuild (identity
///   change) and on disposal. Failed purchases and restores re-evaluate
///   the membership from the stored verification too, so a failure never
///   keeps a stale "confirmed" Pro.
/// - Never touches subscriptions or any other record.
class MembershipController extends Notifier<MembershipView> {
  int _generation = 0;
  bool _refreshQueued = false;
  late MembershipCacheRepository _cache;
  late PurchaseIdentity _identity;
  late PurchaseProvider _provider;
  MembershipCacheRepository? _sessionCache;

  /// The store this build was made for. Riverpod rebuilds lazily, so after
  /// a store switch the generation only advances at the next read; the
  /// store check closes that window.
  LocalStore? _store;

  /// The pending check for the next boundary, and the boundary it waits
  /// for. Owned by one generation.
  Timer? _check;
  DateTime? _checkAt;

  /// The longest a check waits before re-evaluating locally (a long paid
  /// period is reached in steps; no request is made before the boundary).
  static const Duration _maxCheckDelay = Duration(hours: 12);

  @override
  MembershipView build() {
    _cancelCheck();
    ref.onDispose(_cancelCheck);
    final store = ref.watch(activeLocalStoreProvider);
    _provider = ref.watch(purchaseProviderProvider);
    final debug = ref.watch(membershipDebugOverrideProvider);
    final generation = ++_generation;
    _refreshQueued = false;
    _store = store;
    if (store == null) {
      _cache = _sessionCache ??= InMemoryMembershipCacheRepository();
      _identity = PurchaseIdentity.anonymous;
    } else {
      _sessionCache = null;
      _cache = store.membership;
      final userId = store.identity.userId;
      _identity = userId == null
          ? PurchaseIdentity.anonymous
          : PurchaseIdentity.account(userId);
    }
    if (debug != null) {
      // A simulated membership: shown, labelled, never purchasable.
      return MembershipView(
        membership: debug,
        purchasesAvailable: false,
        isDevelopmentPreview: true,
      );
    }
    if (!_provider.isAvailable) {
      return const MembershipView(
        membership: FreeMembership(FreeReason.purchasesUnavailable),
        purchasesAvailable: false,
      );
    }
    if (_provider.requiresAccount && _identity.isAnonymous) {
      // Billfern Pro belongs to an account: a guest is Free and is never
      // looked up with the provider (no customer record, no listeners).
      // The previous account's state is never shown here.
      return MembershipView(
        membership: const FreeMembership(FreeReason.accountRequired),
        isDevelopmentPreview: _provider.isDevelopmentPreview,
        environment: _provider.environment,
        requiresSignIn: true,
      );
    }

    final updates = _provider.updates.listen(
      (info) => _queue.run(() => _accept(generation, info)),
      onError: (Object _) {},
    );
    // Only an offline → online transition counts (a hint, never proof);
    // the signal may emit the current state when first listened to.
    bool? wasOnline;
    final connectivity = ref.read(connectivitySignalProvider).changes.listen((
      online,
    ) {
      final previous = wasOnline;
      wasOnline = online;
      if (online && previous == false) refresh();
    }, onError: (Object _) {});
    ref.onDispose(() {
      updates.cancel();
      connectivity.cancel();
    });

    unawaited(_queue.run(() => _identifyAndRefresh(generation)));
    final cache = _cache.cache;
    return MembershipView(
      membership: cache.verification == null
          ? const UnknownMembership(UnknownReason.loading)
          : MembershipPolicy.fromCache(cache, _now()),
      verification: VerificationStatus.refreshing,
      isDevelopmentPreview: _provider.isDevelopmentPreview,
      environment: _provider.environment,
    );
  }

  MembershipOperationQueue get _queue =>
      ref.read(membershipOperationQueueProvider);

  DateTime _now() => ref.read(clockProvider)();

  /// Whether work started for [generation] may still publish: the
  /// provider is alive, hasn't rebuilt since, and the active store (the
  /// identity) is still the one it was built for.
  bool _isCurrent(int generation) =>
      ref.mounted &&
      generation == _generation &&
      identical(ref.read(activeLocalStoreProvider), _store);

  /// Asks the provider again (manual retry, resume, connectivity).
  Future<void> refresh() {
    if (!_provider.isAvailable || _refreshQueued || state.requiresSignIn) {
      return Future.value();
    }
    _refreshQueued = true;
    final generation = _generation;
    return _queue.run(() async {
      if (_isCurrent(generation)) _refreshQueued = false;
      await _refresh(generation);
    });
  }

  /// The app returned to the foreground.
  Future<void> onResume() => refresh();

  /// Buys [offerId]. Returns the activity it ended with.
  Future<PurchaseActivity> purchase(String offerId) async {
    if (!_provider.isAvailable) {
      return const PurchaseActivity.failed(
        PurchaseFailure.purchasesUnavailable,
      );
    }
    // Never started for a guest: the screen asks them to sign in first.
    if (state.requiresSignIn) {
      return const PurchaseActivity.failed(PurchaseFailure.accountRequired);
    }
    if (state.activity.isBusy) return state.activity;
    final generation = _generation;
    state = state.copyWith(activity: PurchaseActivity.purchasing);
    return _queue.run(() async {
      if (!_isCurrent(generation)) return PurchaseActivity.idle;
      final PurchaseResult result;
      try {
        result = await _provider.purchase(offerId);
      } on PurchaseProviderException catch (e) {
        _reevaluate(generation);
        return _finish(generation, PurchaseActivity.failed(e.failure));
      } on Object {
        _reevaluate(generation);
        return _finish(
          generation,
          const PurchaseActivity.failed(PurchaseFailure.unknown),
        );
      }
      switch (result) {
        case PurchaseCompleted(:final info):
          await _accept(generation, info);
          // Completed but not yet active: the store hasn't confirmed
          // payment. Pro stays off until a verified update arrives.
          return _finish(
            generation,
            info.pro.isActive
                ? PurchaseActivity.idle
                : PurchaseActivity.pending,
          );
        case PurchasePending():
          return _finish(generation, PurchaseActivity.pending);
        case PurchaseCancelled():
          // Not an error, and never a change to the membership.
          return _finish(generation, PurchaseActivity.idle);
      }
    });
  }

  /// Restores the store account's purchases for the current identity.
  Future<PurchaseActivity> restore() async {
    if (!_provider.isAvailable) {
      return const PurchaseActivity.failed(
        PurchaseFailure.purchasesUnavailable,
      );
    }
    if (state.requiresSignIn) {
      return const PurchaseActivity.failed(PurchaseFailure.accountRequired);
    }
    if (state.activity.isBusy) return state.activity;
    final generation = _generation;
    state = state.copyWith(activity: PurchaseActivity.restoring);
    return _queue.run(() async {
      if (!_isCurrent(generation)) return PurchaseActivity.idle;
      try {
        final info = await _provider.restore();
        await _accept(generation, info);
        return _finish(
          generation,
          PurchaseActivity.restored(
            info.pro.isActive
                ? RestoreOutcome.restored
                : RestoreOutcome.nothingToRestore,
          ),
        );
      } on PurchaseProviderException catch (e) {
        _reevaluate(generation);
        return _finish(generation, PurchaseActivity.failed(e.failure));
      } on Object {
        _reevaluate(generation);
        return _finish(
          generation,
          const PurchaseActivity.failed(PurchaseFailure.unknown),
        );
      }
    });
  }

  /// The plans currently offered, or an empty list when unavailable.
  Future<List<MembershipOffer>> offers() async {
    if (!_provider.isAvailable) return const [];
    final generation = _generation;
    return _queue.run(() async {
      if (!_isCurrent(generation)) return const <MembershipOffer>[];
      try {
        return await _provider.offers();
      } on Object {
        return const <MembershipOffer>[];
      }
    });
  }

  /// The plans for the paywall, telling "none offered" apart from a
  /// failure. Never fabricates an offer.
  Future<OffersResult> loadOffers() async {
    if (!_provider.isAvailable) return const OffersUnavailable();
    final generation = _generation;
    return _queue.run(() async {
      if (!_isCurrent(generation)) return const OffersUnavailable();
      try {
        final offers = await _provider.offers();
        return OffersLoaded(List.unmodifiable(offers));
      } on PurchaseProviderException catch (e) {
        return OffersFailed(e.failure);
      } on Object {
        return const OffersFailed(PurchaseFailure.unknown);
      }
    });
  }

  /// Where the store lets the customer manage the membership, if the
  /// provider knows. `null` otherwise (the screen then explains where to
  /// find it in the store).
  Future<Uri?> managementUrl() async {
    if (!_provider.isAvailable || state.requiresSignIn) return null;
    try {
      return await _provider.managementUrl();
    } on Object {
      return null;
    }
  }

  /// Clears a finished purchase or restore result (after it was shown).
  void acknowledgeActivity() {
    if (!state.activity.isBusy && state.activity != PurchaseActivity.pending) {
      state = state.copyWith(activity: PurchaseActivity.idle);
    }
  }

  PurchaseActivity _finish(int generation, PurchaseActivity activity) {
    if (_isCurrent(generation)) state = state.copyWith(activity: activity);
    return activity;
  }

  Future<void> _identifyAndRefresh(int generation) async {
    if (!_isCurrent(generation)) return;
    try {
      await _provider.initialize();
      if (!_isCurrent(generation)) return;
      await _provider.identify(_identity);
    } on Object catch (e) {
      await _fallBack(
        generation,
        e is PurchaseProviderException ? e.failure : PurchaseFailure.unknown,
      );
      return;
    }
    await _refresh(generation);
  }

  Future<void> _refresh(int generation) async {
    if (!_isCurrent(generation)) return;
    state = state.copyWith(verification: VerificationStatus.refreshing);
    try {
      final info = await _provider.customerInfo(refresh: true);
      await _accept(generation, info);
    } on Object catch (e) {
      await _fallBack(
        generation,
        e is PurchaseProviderException ? e.failure : PurchaseFailure.unknown,
      );
    }
  }

  /// Stores and shows a verified answer, if it is still for the current
  /// identity.
  Future<void> _accept(int generation, CustomerInfo info) async {
    if (!_isCurrent(generation)) return;
    final repository = _cache;
    if (MembershipPolicy.isOutdated(repository.cache, info.observedAt)) {
      // An older answer (a cached replay) never replaces a newer one; the
      // stored verification decides, evaluated at the current time.
      state = state.copyWith(
        membership: MembershipPolicy.current(repository.cache, _now()),
        verification: VerificationStatus.idle,
      );
      _scheduleCheck(generation);
      return;
    }
    final now = _now();
    final next = MembershipPolicy.afterVerification(
      repository.cache,
      info.pro,
      deviceNow: now,
      serverTime: info.serverTime,
      observedAt: info.observedAt,
    );
    try {
      await repository.save(next);
    } on Object {
      // Shown anyway; the next verification stores it again.
    }
    if (!_isCurrent(generation)) return;
    state = state.copyWith(
      // Only a fresh answer is a confirmation; a cached one is shown as
      // cached (it can't extend access: grace is fixed by the expiry).
      membership: MembershipPolicy.isFresh(info.observedAt, now)
          ? MembershipPolicy.confirmed(info.pro)
          : MembershipPolicy.fromCache(next, now),
      verification: VerificationStatus.idle,
      clearFailure: true,
    );
    _scheduleCheck(generation);
  }

  /// The provider couldn't answer: the stored verification decides.
  Future<void> _fallBack(int generation, PurchaseFailure failure) async {
    if (!_isCurrent(generation)) return;
    final repository = _cache;
    final now = _now();
    final cache = repository.cache;
    final membership = MembershipPolicy.fromCache(cache, now);
    try {
      await repository.save(
        cache.copyWith(
          clockHighWater: MembershipPolicy.nextHighWater(cache, now),
        ),
      );
    } on Object {
      // Best effort.
    }
    if (!_isCurrent(generation)) return;
    state = state.copyWith(
      membership: membership,
      verification: VerificationStatus.failed,
      lastFailure: failure,
    );
    _scheduleCheck(generation);
  }

  /// A purchase or restore failed: the stored verification decides what
  /// is shown now (a fresh confirmation stays confirmed; anything older is
  /// cached, in grace or needs verification). Never extends anything.
  void _reevaluate(int generation) {
    if (!_isCurrent(generation)) return;
    state = state.copyWith(
      membership: MembershipPolicy.current(_cache.cache, _now()),
    );
    _scheduleCheck(generation);
  }

  void _cancelCheck() {
    _check?.cancel();
    _check = null;
    _checkAt = null;
  }

  /// Waits for the next boundary of the stored verification (if any).
  void _scheduleCheck(int generation) {
    _cancelCheck();
    if (!_isCurrent(generation) || state.requiresSignIn) return;
    final now = _now();
    final next = MembershipPolicy.nextChange(_cache.cache, now);
    if (next == null) return;
    var delay = next.difference(now.toUtc());
    if (delay.isNegative) delay = Duration.zero;
    if (delay > _maxCheckDelay) delay = _maxCheckDelay;
    _checkAt = next;
    _check = ref.read(membershipTimerFactoryProvider)(
      delay,
      () => _onCheck(generation, next),
    );
  }

  /// A scheduled check fired. At the end of the paid period the provider
  /// is asked once (a renewal, an expiry or a refund); otherwise the
  /// membership is re-evaluated locally, without a request.
  void _onCheck(int generation, DateTime boundary) {
    if (!_isCurrent(generation) || _checkAt != boundary) return;
    _check = null;
    _checkAt = null;
    unawaited(
      _queue.run(() async {
        if (!_isCurrent(generation)) return;
        final now = _now();
        final reached = !now.toUtc().isBefore(boundary);
        if (reached && MembershipPolicy.paidPeriodEnded(_cache.cache, now)) {
          await _refresh(generation);
        } else {
          _reevaluate(generation);
        }
      }),
    );
  }
}

/// The paywall's plans.
sealed class OffersResult {
  const OffersResult();
}

/// The provider's plans (possibly none).
final class OffersLoaded extends OffersResult {
  const OffersLoaded(this.offers);

  final List<MembershipOffer> offers;
}

/// Purchases aren't available in this build (or the identity changed).
final class OffersUnavailable extends OffersResult {
  const OffersUnavailable();
}

/// The provider couldn't load the plans; retrying may help.
final class OffersFailed extends OffersResult {
  const OffersFailed(this.failure);

  final PurchaseFailure failure;
}

final membershipProvider =
    NotifierProvider<MembershipController, MembershipView>(
      MembershipController.new,
    );

/// Whether [ProFeature] is available to the active identity right now.
/// Sample mode is a demo of every feature. Nothing enforces this until the
/// gate's milestone is approved.
final proFeatureAccessProvider = Provider.family<AccessDecision, ProFeature>((
  ref,
  feature,
) {
  final membership = ref.watch(
    membershipProvider.select((view) => view.membership),
  );
  final sample = ref.watch(dataModeProvider) == DataMode.sample;
  return FeatureAccess.check(feature, membership, sampleMode: sample);
});

/// The free-limit decision for [LimitAction] on the active identity's
/// personal subscriptions (never sample data). Not enforced yet.
final subscriptionLimitProvider = Provider.family<LimitDecision, LimitAction>((
  ref,
  action,
) {
  ref.watch(subscriptionDataRevisionProvider);
  final membership = ref.watch(
    membershipProvider.select((view) => view.membership),
  );
  final sample = ref.watch(dataModeProvider) == DataMode.sample;
  return SubscriptionLimit.check(
    action,
    subscriptions: ref.read(personalSubscriptionRepositoryProvider).fetchAll(),
    membership: membership,
    sampleMode: sample,
  );
});
