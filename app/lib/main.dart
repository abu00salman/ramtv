import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'engine/engine.dart';
import 'store.dart';
import 'device_profile.dart';
import 'perf.dart';
import 'theme.dart';
import 'ui/screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Perf.startFrameMonitor();
  // Samsung TVs play through AVPlay; libmpv is not available there.
  if (!PlaybackEngine.usesAvplay) MediaKit.ensureInitialized();
  await DeviceProfile.initialize();
  await store.init();
  themeController.load(store.prefs);
  runApp(const RamTvApp());
}

class RamTvApp extends StatefulWidget {
  const RamTvApp({super.key});

  @override
  State<RamTvApp> createState() => _RamTvAppState();
}

class _RamTvAppState extends State<RamTvApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeController.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    themeController.removeListener(_onThemeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangePlatformBrightness() {
    if (themeController.mode == AppThemeMode.auto && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final palette = themeController.resolve(brightness);
    Pal.current = palette;
    final theme = buildTheme(palette);
    return MaterialApp(
      title: 'RaM tv',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: palette.dark ? ThemeMode.dark : ThemeMode.light,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      locale: themeController.lang == null ? null : Locale(themeController.lang!),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        var scale = 1.0;
        if (DeviceProfile.isTelevision) {
          // Scale text with the screen height (540dp = 1x) so 1080p TVs at any density stay readable.
          scale = (media.size.height / 540 * 1.1).clamp(1.15, 1.6).toDouble();
        }
        if (themeController.simple) scale *= 1.2;
        Widget content = child!;
        if (scale != 1.0) {
          content = MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(scale)),
            child: content,
          );
        }
        final inset = themeController.topInset;
        if (inset > 0) {
          // Some head units draw their status bar over the app: keep content below it.
          final m = MediaQuery.of(context);
          content = Padding(
            padding: EdgeInsets.only(top: inset),
            child: MediaQuery(
              data: m.copyWith(size: Size(m.size.width, (m.size.height - inset).clamp(1.0, m.size.height).toDouble())),
              child: content,
            ),
          );
        }
        if (palette.glass) {
          content = Stack(
            children: [const Positioned.fill(child: GlassBackground()), content],
          );
        }
        return content;
      },
      home: const RootScreen(),
    );
  }
}
