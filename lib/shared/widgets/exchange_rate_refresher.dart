import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/currency_providers.dart';

/// Checks for new exchange rates when the app starts and returns to the
/// foreground. Shows nothing, and never delays or blocks the app.
class ExchangeRateRefresher extends ConsumerStatefulWidget {
  const ExchangeRateRefresher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ExchangeRateRefresher> createState() =>
      _ExchangeRateRefresherState();
}

class _ExchangeRateRefresherState extends ConsumerState<ExchangeRateRefresher> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  void _refresh() =>
      unawaited(ref.read(exchangeRatesProvider.notifier).refreshIfDue());

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
