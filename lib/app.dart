import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speakify/core/theme/app_theme.dart';
import 'package:speakify/presentation/screens/library_screen.dart';
import 'package:speakify/presentation/screens/reader_screen.dart';
import 'package:speakify/presentation/widgets/password_dialog.dart';
import 'package:speakify/services/platform/pdf_intent_service.dart';
import 'package:speakify/state/providers.dart';

/// Root widget that wires up Light/Dark theming and listens for incoming
/// Android "Open with" / "Share" and iOS "Open in" PDF intents.
class SpeakifyApp extends ConsumerStatefulWidget {
  const SpeakifyApp({super.key});

  @override
  ConsumerState<SpeakifyApp> createState() => _SpeakifyAppState();
}

class _SpeakifyAppState extends ConsumerState<SpeakifyApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<IncomingPdfIntent>? _intentSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initIncomingIntentListener());
    });
  }

  Future<void> _initIncomingIntentListener() async {
    final intentService = ref.read(pdfIntentServiceProvider);

    _intentSub = intentService.incomingPdfStream.listen(
      (incoming) => unawaited(_handleIncomingPdf(incoming)),
      onError: (Object error) {
        _showGlobalError('Could not receive shared PDF: $error');
      },
    );

    try {
      final initial = await intentService.getInitialPdfIntent();
      if (initial != null) {
        await _handleIncomingPdf(initial);
      }
    } catch (e) {
      _showGlobalError(e.toString());
    }
  }

  Future<void> _handleIncomingPdf(IncomingPdfIntent incoming) async {
    var attempts = 0;
    final opened = await ref.read(readerProvider.notifier).openIncomingIntent(
      incoming,
      passwordProvider: () async {
        final ctx = _navigatorKey.currentContext;
        if (ctx == null) return null;
        final isRetry = attempts > 0;
        attempts++;
        return showPdfPasswordDialog(ctx, isRetry: isRetry);
      },
    );

    if (opened) {
      final nav = _navigatorKey.currentState;
      if (nav != null) {
        nav.popUntil((route) => route.isFirst);
        await nav.push(
          MaterialPageRoute<void>(builder: (_) => const ReaderScreen()),
        );
      }
    }
  }

  void _showGlobalError(String message) {
    final ctx = _navigatorKey.currentContext;
    if (ctx == null) return;
    ScaffoldMessenger.of(ctx)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    unawaited(_intentSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(
      settingsProvider.select((s) => s.settings.themeMode),
    );

    return MaterialApp(
      title: 'Speakify',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: const LibraryScreen(),
    );
  }
}
