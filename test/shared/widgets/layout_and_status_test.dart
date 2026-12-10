import 'package:billfern/core/router/back_navigation.dart';
import 'package:billfern/core/theme/theme.dart';
import 'package:billfern/shared/widgets/content_inset_builder.dart';
import 'package:billfern/shared/widgets/status_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  group('ContentInsetBuilder', () {
    test('keeps the standard inset on phones', () {
      expect(ContentInsetBuilder.insetFor(390), AppSpacing.screenHorizontal);
    });

    test('centres the content width on wide screens', () {
      final width = AppSizes.contentMaxWidth + 400;
      expect(ContentInsetBuilder.insetFor(width), 200);
    });

    test('honours a larger minimum', () {
      expect(
        ContentInsetBuilder.insetFor(390, minimum: AppSpacing.xl),
        AppSpacing.xl,
      );
    });

    testWidgets('passes the inset for the available width', (tester) async {
      tester.view.physicalSize = Size(AppSizes.contentMaxWidth + 200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      double? seen;
      await tester.pumpWidget(
        ContentInsetBuilder(
          builder: (context, inset) {
            seen = inset;
            return const SizedBox();
          },
        ),
      );
      expect(seen, 100);
    });
  });

  group('popOrGo', () {
    Widget backButton(BuildContext context) => TextButton(
      onPressed: () => context.popOrGo('/fallback'),
      child: const Text('back'),
    );

    Future<GoRouter> pumpRouter(WidgetTester tester, String initial) async {
      final router = GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('home')),
          GoRoute(
            path: '/screen',
            builder: (context, _) => backButton(context),
          ),
          GoRoute(path: '/fallback', builder: (_, _) => const Text('fallback')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('pops when there is a previous screen', (tester) async {
      final router = await pumpRouter(tester, '/');
      router.push('/screen');
      await tester.pumpAndSettle();
      await tester.tap(find.text('back'));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('goes to the fallback when opened directly', (tester) async {
      await pumpRouter(tester, '/screen');
      await tester.tap(find.text('back'));
      await tester.pumpAndSettle();
      expect(find.text('fallback'), findsOneWidget);
    });
  });

  testWidgets('showStatusMessage replaces the current message', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    showStatusMessage(context, 'First');
    await tester.pumpAndSettle();
    showStatusMessage(context, StatusCopy.saveFailed);
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text(StatusCopy.saveFailed), findsOneWidget);
  });
}
