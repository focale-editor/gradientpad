import 'package:gradientpad/gradientpad.dart';
import 'package:material_ui/material_ui.dart';

/// Starts the standalone GradientPad playground.
void main() => runApp(const DemoApp());

/// Demonstrates a host application with an independent layout and theme.
class DemoApp extends StatelessWidget {
  /// Creates the sample application.
  const DemoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GradientPad',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315995)),
      scaffoldBackgroundColor: const Color(0xffebeff6),
    ),
    home: const Scaffold(body: SafeArea(child: _Demo())),
  );
}

/// Holds the editable example data.
class _Demo extends StatefulWidget {
  /// Creates the interactive example.
  const _Demo();

  @override
  State<_Demo> createState() => _DemoState();
}

/// Rebuilds the example on each user edit.
class _DemoState extends State<_Demo> {
  /// Current edited swatches.
  ColorGradient _value = ColorGradient(
    stops: const [
      GradientStop(position: 0, color: 0xff142757),
      GradientStop(position: 0.38, color: 0xff6655c9),
      GradientStop(position: 0.7, color: 0xffed7792),
      GradientStop(position: 1, color: 0xffffcf83),
    ],
  );

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 500 ? 14 : 28),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                const Text(
                  'GradientPad',
                  style: TextStyle(color: Color(0xff335ca1), fontWeight: .w700, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                Text('Gradient stops', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: .w700)),
                const SizedBox(height: 6),
                const Text('Click the strip to sample a new color. Drag its handle, change its opacity or switch interpolation.', style: TextStyle(color: Color(0xff475675), height: 1.5)),
                const SizedBox(height: 22),
                GradientEditor(value: _value, onChanged: (gradient) => setState(() => _value = gradient)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
