<p align="center">
  <img src="screenshots/overview.png" alt="GradientPad package illustration" width="180">
</p>

# GradientPad

GradientPad edits gradients in Flutter with a sampled preview and precise control over each color stop. The immutable ramp model can also drive custom painters.

![A four-stop gradient with opacity, midpoint and smoothing controls.](screenshots/example.png)

## Supported features

- Perceptual OKLab, linear light, encoded RGB, classic, smooth and striped interpolation.
- Movable stops, midpoints, smoothing, alpha, hex colors and reversal.
- Separate opacity knots, coincident stops and left-hand sampling at hard edges.
- JSON round trips, customizable captions and a host-provided color selector.

## Getting started

```sh
flutter pub add gradientpad material_ui
```

```dart
import 'package:gradientpad/gradientpad.dart';
import 'package:material_ui/material_ui.dart';
```

In a stateful widget, place the following members in the `State` class. The example uses a `MaterialApp` and a `Scaffold`.

```dart
ColorGradient ramp = ColorGradient.blackToWhite;

@override
Widget build(BuildContext context) => GradientEditor(
  value: ramp,
  onChanged: (next) => setState(() => ramp = next),
);
```

See the [usage guide](docs/usage.md) for details and limits.

## Example

Run the [example](example/lib/main.dart) from a local checkout.

```sh
cd example
flutter pub get
flutter run -d linux
```

See the [contributing guidelines](CONTRIBUTING.md) for development setup and checks.

---

Built for **[Focale](https://focale-editor.app)**, an advanced local image editor. Discover what these packages make possible in a real creative workflow.
