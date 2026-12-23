import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/look.dart';
import 'home.dart';

/// Three seconds of branding while the engine, drafts and encoder check load behind it.
class SplashScreen extends StatefulWidget {
  final AppState state;
  const SplashScreen({super.key, required this.state});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final _bar = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await Future.wait([_bar.forward().orCancel, widget.state.warmUp()]);
    } on TickerCanceled {
      return;
    } catch (e) {
      if (mounted) setState(() => _error = 'Cutvex could not start: $e');
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) => HomeScreen(state: widget.state),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0B0B10),
        body: SafeArea(
          child: Center(child: Column(children: [
            const Spacer(flex: 5),
            const CutvexLogo(size: 104),
            const SizedBox(height: 24),
            const Text('Cutvex',
                style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -.5)),
            const Spacer(flex: 4),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(_error!, textAlign: TextAlign.center),
              )
            else
              Container(
                width: 176,
                height: 5,
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                    color: Colors.white12, borderRadius: BorderRadius.circular(3)),
                child: AnimatedBuilder(
                  animation: _bar,
                  builder: (_, __) => FractionallySizedBox(
                    widthFactor: _bar.value,
                    child: Container(decoration: const BoxDecoration(gradient: kBrand)),
                  ),
                ),
              ),
            const SizedBox(height: 56),
          ])),
        ),
      );
}
