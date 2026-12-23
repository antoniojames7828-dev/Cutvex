import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_state.dart';
import 'core/look.dart';
import 'screens/splash.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(CutvexApp(state: AppState()));
}

class CutvexApp extends StatelessWidget {
  final AppState state;
  const CutvexApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Cutvex Editor',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: const ColorScheme.dark(primary: kBlue, secondary: kViolet),
          scaffoldBackgroundColor: Colors.black,
        ),
        home: SplashScreen(state: state),
      );
}
