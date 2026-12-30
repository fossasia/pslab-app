import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:pslab/console_helper_dummy.dart'
    if (dart.library.io) 'package:pslab/console_helper.dart' as console_helper;
import 'package:pslab/providers/instrument_filter_provider.dart';

import 'package:pslab/providers/sht21_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/providers/board_state_provider.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/settings_config_provider.dart';
import 'package:pslab/others/about_us_version_resolver.dart';
import 'package:pslab/view/accelerometer_screen.dart';
import 'package:pslab/view/barometer_screen.dart';
import 'package:pslab/view/connect_device_screen.dart';
import 'package:pslab/view/faq_screen.dart';
import 'package:pslab/view/firmware_flasher_screen.dart';
import 'package:pslab/view/gas_sensor_screen.dart';
import 'package:pslab/view/gyroscope_screen.dart';
import 'package:pslab/view/instruments_screen.dart';
import 'package:pslab/view/logged_data_screen.dart';
import 'package:pslab/view/logic_analyzer_screen.dart';
import 'package:pslab/view/luxmeter_screen.dart';
import 'package:pslab/view/multimeter_screen.dart';
import 'package:pslab/view/oscilloscope_screen.dart';
import 'package:pslab/view/power_source_screen.dart';
import 'package:pslab/view/robotic_arm_screen.dart';
import 'package:pslab/view/sensors_screen.dart';
import 'package:pslab/view/settings_screen.dart';
import 'package:pslab/view/about_us_screen.dart';
import 'package:pslab/view/software_licenses_screen.dart';
import 'package:pslab/view/compass_screen.dart';
import 'package:pslab/view/soundmeter_screen.dart';
import 'package:pslab/view/thermometer_screen.dart';
import 'package:pslab/view/wave_generator_screen.dart';
import 'package:pslab/view/experiments_screen.dart';
import 'package:pslab/view/oled_display_screen.dart';
import 'constants.dart';

import 'package:pslab/src/rust/frb_generated.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await RustLib.init();
  } catch (e, stack) {
    debugPrint("RustLib.init error: $e\n$stack");
  }

  if (!kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS) &&
      args.any((a) => a == '-v' || a == '--version')) {
    if (Platform.isWindows) {
      console_helper.attachParentConsole();
    }
    final version = (await resolveAboutUsVersion()).trim();
    stdout.writeln(version.isNotEmpty ? version : 'Unknown');
    await stdout.flush();
    exit(0);
  }

  setupLocator();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsConfigProvider>(
          create: (context) => SettingsConfigProvider(),
        ),
        ChangeNotifierProvider<BoardStateProvider>(
          create: (context) => getIt<BoardStateProvider>(),
        ),
        ChangeNotifierProvider(create: (_) => HardwareFilterProvider()),
        ChangeNotifierProvider<SHT21Provider>(
          create: (context) => getIt<SHT21Provider>(),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // Track the initialization Future instead of boolean flag
  // This prevents race conditions from concurrent builder calls
  static Future<void>? _initFuture;

  @override
  Widget build(BuildContext context) {
    AppLocalizations? appLocalizations;
    _preCacheImages(context);
    return ScreenUtilInit(
      designSize: const Size(360, 690),
      builder: (context, child) {
        return Consumer<SettingsConfigProvider>(
          builder: (context, provider, child) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: Locale(provider.config.languageCode),
              builder: (context, child) {
                registerAppLocalizations(AppLocalizations.of(context)!);
                // Initialize only once using null-aware assignment
                // Subsequent calls reuse the same Future, preventing concurrent init
                _initFuture ??= getIt<BoardStateProvider>().initialize();
                appLocalizations = getIt.get<AppLocalizations>();
                return child!;
              },
              theme: ThemeData(
                colorSchemeSeed: Colors.white,
                useMaterial3: true,
              ),
              localizationsDelegates: <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                flutter_localizations.GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              initialRoute: '/',
              routes: {
                '/': (context) =>
                    const _LocaleAware(child: InstrumentsScreen()),
                '/oscilloscope': (context) =>
                    const _LocaleAware(child: OscilloscopeScreen()),
                '/multimeter': (context) =>
                    const _LocaleAware(child: MultimeterScreen()),
                '/waveGenerator': (context) =>
                    const _LocaleAware(child: WaveGeneratorScreen()),
                '/logicAnalyzer': (context) =>
                    const _LocaleAware(child: LogicAnalyzerScreen()),
                '/powerSource': (context) =>
                    const _LocaleAware(child: PowerSourceScreen()),
                '/compass': (context) =>
                    const _LocaleAware(child: CompassScreen()),
                '/connectDevice': (context) =>
                    const _LocaleAware(child: ConnectDeviceScreen()),
                '/faq': (context) => _LocaleAware(child: FAQScreen()),
                '/settings': (context) =>
                    const _LocaleAware(child: SettingsScreen()),
                '/aboutUs': (context) =>
                    const _LocaleAware(child: AboutUsScreen()),
                '/softwareLicenses': (context) =>
                    _LocaleAware(child: SoftwareLicensesScreen()),
                '/accelerometer': (context) =>
                    const _LocaleAware(child: AccelerometerScreen()),
                '/gyroscope': (context) =>
                    const _LocaleAware(child: GyroscopeScreen()),
                '/roboticArm': (context) =>
                    const _LocaleAware(child: RoboticArmScreen()),
                '/luxmeter': (context) =>
                    const _LocaleAware(child: LuxMeterScreen()),
                '/barometer': (context) =>
                    const _LocaleAware(child: BarometerScreen()),
                '/soundmeter': (context) =>
                    const _LocaleAware(child: SoundMeterScreen()),
                '/thermometer': (context) =>
                    const _LocaleAware(child: ThermometerScreen()),
                '/gassensor': (context) =>
                    const _LocaleAware(child: GasSensorScreen()),
                '/sensors': (context) =>
                    const _LocaleAware(child: SensorsScreen()),
                '/experiments': (context) =>
                    const _LocaleAware(child: ExperimentsScreen()),
                '/loggedData': (context) => _LocaleAware(
                      child: LoggedDataScreen(
                        instrumentNames: instrumentNames,
                        appBarName: appLocalizations!.loggedData,
                        instrumentIcons: instrumentIcons,
                      ),
                    ),
                '/oledDisplay': (context) =>
                    const _LocaleAware(child: OledDisplayScreen()),
                '/firmwareUpdate': (context) =>
                    const _LocaleAware(child: FirmwareFlasherScreen()),
              },
            );
          },
        );
      },
    );
  }
}

class _LocaleAware extends StatelessWidget {
  final Widget child;
  const _LocaleAware({required this.child});

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingsConfigProvider>(
      builder: (_, provider, __) => KeyedSubtree(
        key: ValueKey(provider.config.languageCode),
        child: child,
      ),
    );
  }
}

void _preCacheImages(BuildContext context) {
  for (final path in instrumentIcons) {
    precacheImage(AssetImage(path), context);
  }
  precacheImage(
      const AssetImage('assets/icons/ic_nav_header_logo.png'), context);
}
