import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/account/presentation/screens/email_change_screen.dart';
import '../../features/account/presentation/screens/import_guest_data_screen.dart';
import '../../features/account/presentation/screens/sign_in_screen.dart';
import '../../features/account/presentation/screens/verify_email_screen.dart';
import '../../features/analytics/presentation/screens/analytics_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/insights/presentation/screens/budget_editor_screen.dart';
import '../../features/insights/presentation/screens/insight_detail_screen.dart';
import '../../features/insights/presentation/screens/insights_screen.dart';
import '../../features/membership/domain/feature_access.dart';
import '../../features/membership/domain/membership.dart';
import '../../features/membership/presentation/screens/membership_screen.dart';
import '../../features/membership/presentation/screens/paywall_screen.dart';
import '../../features/membership/presentation/widgets/pro_gate.dart';
import '../../features/notifications/presentation/screens/notification_centre_screen.dart';
import '../../features/notifications/presentation/screens/notification_settings_screen.dart';
import '../../features/onboarding/domain/onboarding_step.dart';
import '../../features/onboarding/presentation/providers/onboarding_providers.dart';
import '../../features/onboarding/presentation/screens/welcome_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/settings/presentation/screens/currency_preference_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/subscriptions/presentation/screens/add_subscription_screen.dart';
import '../../features/subscriptions/presentation/screens/subscription_details_screen.dart';
import '../../features/subscriptions/presentation/screens/subscription_form_screen.dart';
import '../../features/subscriptions/presentation/screens/subscriptions_screen.dart';
import 'app_destination.dart';
import 'app_shell.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Application router. Exposed through Riverpod so redirects react to
/// onboarding (and, later, authentication) state.
final appRouterProvider = Provider<GoRouter>((ref) {
  // Re-runs redirects when onboarding completes or is reset.
  final onboardingDone = ValueNotifier<bool>(
    ref.read(onboardingCompletedProvider),
  );
  ref.listen(
    onboardingCompletedProvider,
    (_, done) => onboardingDone.value = done,
  );

  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: AppDestination.home.path,
    refreshListenable: onboardingDone,
    redirect: (context, state) {
      final location = state.matchedLocation;
      final inOnboarding = OnboardingStep.isOnboardingLocation(location);
      // Account screens are reachable from the welcome screen too.
      final inAccountFlow = location.startsWith(AppRoutes.accountPrefix);
      if (!onboardingDone.value && !inOnboarding && !inAccountFlow) {
        return OnboardingStep.first.path;
      }
      if (onboardingDone.value && inOnboarding) {
        return AppDestination.home.path;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: OnboardingStep.welcome.path,
        builder: (context, state) => const WelcomeScreen(),
      ),
      ..._accountRoutes,
      // The paywall opens full-screen above the shell, from any tab.
      GoRoute(
        path: AppRoutes.upgrade,
        name: AppRoutes.upgradeName,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => PaywallScreen(
          initialPlan: BillingPeriod.values
              .asNameMap()[state.uri.queryParameters['plan']],
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          _branch(
            AppDestination.home,
            const DashboardScreen(),
            routes: [
              GoRoute(
                path: AppRoutes.notificationCentreSegment,
                name: AppRoutes.notificationCentreName,
                builder: (context, state) => const NotificationCentreScreen(),
              ),
            ],
          ),
          _branch(
            AppDestination.subscriptions,
            const SubscriptionsScreen(),
            routes: _subscriptionRoutes,
          ),
          _branch(
            AppDestination.analytics,
            const AnalyticsScreen(),
            routes: _insightRoutes,
          ),
          _branch(
            AppDestination.settings,
            const SettingsScreen(),
            routes: [
              GoRoute(
                path: AppRoutes.currencySegment,
                name: AppRoutes.currencyName,
                builder: (context, state) => const CurrencyPreferenceScreen(),
              ),
              GoRoute(
                path: AppRoutes.notificationsSegment,
                name: AppRoutes.notificationsName,
                builder: (context, state) => const NotificationSettingsScreen(),
              ),
              GoRoute(
                path: AppRoutes.profileSegment,
                name: AppRoutes.profileName,
                builder: (context, state) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: AppRoutes.emailChangeSegment,
                    builder: (context, state) => const EmailChangeScreen(),
                  ),
                ],
              ),
              GoRoute(
                path: AppRoutes.membershipSegment,
                name: AppRoutes.membershipName,
                builder: (context, state) => const MembershipScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    onboardingDone.dispose();
  });
  return router;
});

/// Add and edit flows open full-screen above the shell (root navigator) so
/// the floating navigation never covers form actions; details stay inside
/// the Subscriptions tab. `add` is declared before `:id` so it is not
/// mistaken for an id.
final List<RouteBase> _subscriptionRoutes = [
  GoRoute(
    path: 'add',
    parentNavigatorKey: _rootNavigatorKey,
    builder: (context, state) => const AddSubscriptionScreen(),
    routes: [
      GoRoute(
        path: 'custom',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const SubscriptionFormScreen.custom(),
      ),
      GoRoute(
        path: 'service/:catalogId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => SubscriptionFormScreen.catalog(
          catalogId: state.pathParameters['catalogId']!,
        ),
      ),
    ],
  ),
  GoRoute(
    path: ':id',
    builder: (context, state) =>
        SubscriptionDetailsScreen(subscriptionId: state.pathParameters['id']!),
    routes: [
      GoRoute(
        path: 'edit',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => SubscriptionFormScreen.edit(
          subscriptionId: state.pathParameters['id']!,
        ),
      ),
    ],
  ),
];

/// Insights live inside the Analytics tab; the budget editor opens
/// full-screen above the shell, like the other edit flows. `budget` is
/// declared before `:id` so it is not mistaken for an insight id (insight
/// ids always contain ':').
final List<RouteBase> _insightRoutes = [
  GoRoute(
    path: 'insights',
    builder: (context, state) => const ProGatedPage(
      feature: ProFeature.insightsOverview,
      title: 'Your insights',
      child: InsightsScreen(),
    ),
    routes: [
      GoRoute(
        path: 'budget',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const ProGatedPage(
          feature: ProFeature.budget,
          title: 'Monthly budget',
          fullScreen: true,
          child: BudgetEditorScreen(),
        ),
      ),
      GoRoute(
        path: ':id',
        builder: (context, state) => ProGatedPage(
          feature: ProFeature.insightDetails,
          title: 'Insight',
          child: InsightDetailScreen(insightId: state.pathParameters['id']!),
        ),
      ),
    ],
  ),
];

/// Optional account screens, full-screen above the shell.
final List<RouteBase> _accountRoutes = [
  GoRoute(
    path: AppRoutes.signInPath,
    parentNavigatorKey: _rootNavigatorKey,
    builder: (context, state) => SignInScreen(
      createAccount: state.uri.queryParameters['mode'] == 'create',
      returnTo: _safeReturn(state.uri.queryParameters['return']),
    ),
  ),
  GoRoute(
    path: AppRoutes.verifyEmail,
    parentNavigatorKey: _rootNavigatorKey,
    redirect: (context, state) =>
        state.extra is VerifyEmailArgs ? null : AppRoutes.signInPath,
    builder: (context, state) =>
        VerifyEmailScreen(args: state.extra! as VerifyEmailArgs),
  ),
  GoRoute(
    path: AppRoutes.importGuestData,
    parentNavigatorKey: _rootNavigatorKey,
    builder: (context, state) => ImportGuestDataScreen(
      returnTo: _safeReturn(state.uri.queryParameters['return']),
    ),
  ),
];

/// Only in-app paths are accepted as a return location.
String? _safeReturn(String? value) =>
    value != null && value.startsWith('/') && !value.startsWith('//')
    ? value
    : null;

/// Paths of routes nested under the top-level destinations.
abstract final class AppRoutes {
  static const String accountPrefix = '/account';
  static const String signInPath = '/account/sign-in';

  /// Code entry after requesting an email code (needs `VerifyEmailArgs`).
  static const String verifyEmail = '/account/verify';

  /// Consent to upload subscriptions tracked before signing in.
  static const String importGuestData = '/account/import';

  /// Sign-in screen; [createAccount] starts in "create account" mode.
  static String signIn({bool createAccount = false, String? returnTo}) => Uri(
    path: signInPath,
    queryParameters: {if (createAccount) 'mode': 'create', 'return': ?returnTo},
  ).toString();

  static const String currencySegment = 'currency';
  static const String currencyName = 'currencyPreference';

  /// Currency preference screen, pushed inside the Settings tab.
  static const String currency = '/settings/$currencySegment';

  static const String notificationsSegment = 'notifications';
  static const String notificationsName = 'notificationSettings';

  /// Renewal-reminder settings, pushed inside the Settings tab.
  static const String notifications = '/settings/$notificationsSegment';

  static const String profileSegment = 'profile';
  static const String profileName = 'profile';

  /// The personal profile, pushed inside the Settings tab.
  static const String profile = '/settings/$profileSegment';

  static const String emailChangeSegment = 'email';

  /// The verified email change (only offered when enabled, M3).
  static const String emailChange = '$profile/$emailChangeSegment';

  static const String membershipSegment = 'membership';
  static const String membershipName = 'membership';

  /// My membership, pushed inside the Settings tab.
  static const String membership = '/settings/$membershipSegment';

  static const String upgradeName = 'upgrade';

  /// The Billfern Pro plans (paywall), full screen above the shell.
  static const String upgrade = '/membership/upgrade';

  /// The plans screen with [plan] selected (kept across a guest's
  /// sign-in; never starts a purchase by itself).
  static String upgradeFor(BillingPeriod? plan) =>
      Uri(path: upgrade, queryParameters: {'plan': ?plan?.name}).toString();

  /// The guest-data consent screen, continuing to [returnTo] afterwards.
  static String importGuestDataThen(String? returnTo) => Uri(
    path: importGuestData,
    queryParameters: {'return': ?returnTo},
  ).toString();

  static const String notificationCentreSegment = 'notifications';
  static const String notificationCentreName = 'notificationCentre';

  /// The notification centre (the dashboard bell), inside the Home tab so
  /// back returns to the dashboard.
  static const String notificationCentre = '/$notificationCentreSegment';

  /// Catalog picker of the add flow.
  static const String addSubscription = '/subscriptions/add';

  /// Form for a subscription that is not in the catalog.
  static const String addCustomSubscription = '/subscriptions/add/custom';

  /// Form pre-filled from catalog service [catalogId].
  static String addCatalogSubscription(String catalogId) =>
      '/subscriptions/add/service/${Uri.encodeComponent(catalogId)}';

  static String subscriptionDetails(String id) =>
      '/subscriptions/${Uri.encodeComponent(id)}';

  static String editSubscription(String id) =>
      '/subscriptions/${Uri.encodeComponent(id)}/edit';

  /// The Insights overview, inside the Analytics tab.
  static const String insights = '/analytics/insights';

  /// The monthly budget editor (full screen).
  static const String budgetEditor = '/analytics/insights/budget';

  static String insightDetails(String id) =>
      '/analytics/insights/${Uri.encodeComponent(id)}';
}

StatefulShellBranch _branch(
  AppDestination destination,
  Widget screen, {
  List<RouteBase> routes = const [],
}) {
  return StatefulShellBranch(
    routes: [
      GoRoute(
        path: destination.path,
        name: destination.name,
        pageBuilder: (context, state) => NoTransitionPage(child: screen),
        routes: routes,
      ),
    ],
  );
}
