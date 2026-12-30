import 'package:material_ui/material_ui.dart';

import 'core/bridge/sharing_controller.dart';
import 'core/theme/app_theme.dart';
import 'features/home/home_screen.dart';

class SharingApp extends StatefulWidget {
  const SharingApp({
    super.key,
    this.controller,
  });

  final SharingController? controller;

  @override
  State<SharingApp> createState() => _SharingAppState();
}

class _SharingAppState extends State<SharingApp> {
  late final SharingController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SharingController();
    _controller.initialize();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'SHAR-ING',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _controller.themeMode,
          locale: _controller.locale,
          supportedLocales: const [
            Locale('es'),
            Locale('en'),
          ],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          localeResolutionCallback: (deviceLocale, supported) {
            if (deviceLocale != null &&
                deviceLocale.languageCode.toLowerCase().startsWith('es')) {
              return const Locale('es');
            }
            return const Locale('en');
          },
          home: HomeScreen(controller: _controller),
        );
      },
    );
  }
}
