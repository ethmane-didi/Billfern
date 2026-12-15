import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, FlutterAuthClientOptions;

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'core/money/ecb_rates.dart';
import 'core/network/timeout_http_client.dart';
import 'core/utils/currency_formatter.dart';
import 'features/account/data/apple_credentials.dart';
import 'features/account/data/auth_repository.dart';
import 'features/account/data/email_change_gateway.dart';
import 'features/account/presentation/providers/email_change_providers.dart';
import 'features/account/data/supabase_auth_repository.dart';
import 'features/account/presentation/providers/account_providers.dart';
import 'features/membership/data/revenuecat/revenuecat_setup.dart';
import 'features/membership/presentation/providers/membership_providers.dart';
import 'features/notifications/data/notification_device_state.dart';
import 'features/profile/data/profile_remote.dart';
import 'features/profile/presentation/providers/profile_providers.dart';
import 'features/notifications/presentation/providers/notification_providers.dart';
import 'features/sync/data/connectivity_plus_signal.dart';
import 'features/sync/data/supabase_sync_remote.dart';
import 'features/sync/domain/sync_remote.dart';
import 'features/sync/presentation/providers/sync_providers.dart';
import 'shared/data/app_preference_store.dart';
import 'shared/data/currency_preference_store.dart';
import 'shared/data/local_store.dart';
import 'shared/data/pending_erasures.dart';
import 'shared/data/stored_exchange_rate_cache.dart';
import 'shared/providers/currency_providers.dart';
import 'shared/providers/local_store_providers.dart';
import 'shared/providers/subscription_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Manrope is bundled (assets/fonts): never download it.
  GoogleFonts.config.allowRuntimeFetching = false;

  // Numbers (grouping, decimal separator, symbol position) follow the device.
  CurrencyFormatter.configure(PlatformDispatcher.instance.locale);

  // Small settings: loaded once so reads are synchronous afterwards.
  final preferences = await SharedPreferencesWithCache.create(
    cacheOptions: SharedPreferencesWithCacheOptions(
      allowList: {
        ...SharedPreferencesCurrencyPreferenceStore.keys,
        ...PreferenceKeys.all,
        ...NotificationDeviceKeys.all,
        PendingErasures.key,
        StoredExchangeRateCache.key,
      },
    ),
  );

  // Exchange rates: the newest of the bundled and last downloaded ones.
  final rateCache = StoredExchangeRateCache(
    SharedPreferencesAppStore(preferences),
    bundled: await EcbRates.loadBundled(rootBundle),
  );

  // Optional backend. Without configuration (or if initialisation fails)
  // Billfern runs fully local-only.
  final config = SupabaseConfig.fromEnvironment();
  AuthRepository auth = const LocalOnlyAuthRepository();
  SyncRemote? remote;
  ProfileRemote? profileRemote;
  EmailChangeGateway? emailChange;
  if (config.isConfigured) {
    try {
      await Supabase.initialize(
        url: config.url,
        publishableKey: config.publishableKey,
        // Time-limited requests: a request (or shared token refresh) that
        // hangs when the network drops must not block sync after reconnecting.
        httpClient: TimeoutHttpClient(http.Client()),
        authOptions: const FlutterAuthClientOptions(
          localStorage: SecureSessionStorage(),
          // Apple signs in natively and email codes are typed in: no
          // deep-link callbacks are used.
          detectSessionInUri: false,
        ),
      );
      final client = Supabase.instance.client;
      auth = SupabaseAuthRepository(
        client,
        apple: defaultTargetPlatform == TargetPlatform.iOS
            ? const NativeAppleCredentials()
            : null,
      );
      remote = SupabaseSyncRemote(client);
      profileRemote = SupabaseProfileRemote(client);
      emailChange = SupabaseEmailChangeGateway(client);
    } on Object catch (error) {
      // Never log configuration values or tokens.
      debugPrint('Cloud sync unavailable (${error.runtimeType}); local-only.');
    }
  }

  // Each identity has its own database file; open the one for the restored
  // session (or the guest database).
  final documents = await getApplicationDocumentsDirectory();
  final opener = SembastLocalStoreOpener(databaseFactoryIo, documents.path);
  final userId = auth.currentUser?.id;
  final initialIdentity = userId == null
      ? LocalIdentity.guest
      : LocalIdentity.account(userId);
  // Files of deleted accounts that couldn't be erased at the time.
  await PendingErasures(SharedPreferencesAppStore(preferences))
      .retry(opener, keep: initialIdentity);
  final initialStore = await opener.open(initialIdentity);

  runApp(
    ProviderScope(
      overrides: [
        currencyPreferenceStoreProvider.overrideWithValue(
          SharedPreferencesCurrencyPreferenceStore(preferences),
        ),
        appPreferenceStoreProvider.overrideWithValue(
          SharedPreferencesAppStore(preferences),
        ),
        exchangeRateCacheProvider.overrideWithValue(rateCache),
        exchangeRateSourceProvider.overrideWithValue(
          EcbExchangeRateSource(TimeoutHttpClient(http.Client())),
        ),
        supabaseConfigProvider.overrideWithValue(config),
        authRepositoryProvider.overrideWithValue(auth),
        syncRemoteProvider.overrideWithValue(remote),
        profileRemoteProvider.overrideWithValue(profileRemote),
        // Offered only with BILLFERN_EMAIL_CHANGE=true (hosted settings
        // approval pending).
        emailChangeGatewayProvider.overrideWithValue(emailChange),
        // RevenueCat when this build has a valid public key (iOS and
        // Android only). Nothing is configured or requested here.
        storePurchaseProviderProvider.overrideWithValue(
          storePurchaseProvider(),
        ),
        // Connectivity is only watched when cloud sync is possible (and
        // only while signed in; see SyncController).
        if (remote != null)
          connectivitySignalProvider.overrideWithValue(
            ConnectivityPlusSignal(),
          ),
        localStoreOpenerProvider.overrideWithValue(opener),
        initialLocalStoreProvider.overrideWithValue(initialStore),
        // Notification adapter and platform time-zone rules (iOS and
        // Android). Nothing is initialized, scheduled or requested here.
        ...platformNotificationOverrides(),
      ],
      child: const BillfernApp(),
    ),
  );
}
