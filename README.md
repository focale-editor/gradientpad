<p align="center">
  <img src="screenshots/overview.png" alt="GradientPad package illustration" width="180">
</p>

# GradientPad

GradientPad is a gradient editor for Flutter. Users click the strip to add a color stop, drag stops and midpoints, and set exact colors, positions and opacity.

The `ColorGradient` model can also be used on its own. It interpolates in perceptual OKLab, linear light or encoded RGB, and samples colors for your own painters or shaders. Color pickers are left to your application, which can supply its own through `colorBuilder`.

![A four-stop gradient with opacity, midpoint and smoothing controls.](screenshots/example.png)

## Supported features

- Perceptual OKLab, linear light and encoded RGB interpolation, plus classic, smooth and striped ramps.
- Movable stops and midpoints, smoothing, alpha, hexadecimal colors and reversal.
- An independent opacity ramp, coincident stops for hard edges and sampling on either side of an edge.
- JSON serialization, customizable labels and a host-provided color selector.

## Installation

Add GradientPad to a Flutter project, together with `material_ui`, which provides the widgets used below:

```sh
flutter pub add gradientpad material_ui
```

## Usage

Keep the gradient in a `State` object and pass the updated value back from `onChanged`:

```dart
import 'package:gradientpad/gradientpad.dart';
import 'package:material_ui/material_ui.dart';

ColorGradient ramp = ColorGradient.blackToWhite;

@override
Widget build(BuildContext context) => GradientEditor(
  value: ramp,
  onChanged: (next) => setState(() => ramp = next),
);
```

The editor keeps no copy of the gradient, so always pass it the latest value. Use `onChangeEnd` to record an undo step, and `ramp.sample(position)` to read a packed ARGB color anywhere along the gradient.

## More documentation

- [Usage guide](docs/usage.md): stop editing, opacity, rendering and color-managed ramps.
- [API reference](https://pub.dev/documentation/gradientpad/latest/)

## Example and development

The [example](example/lib/main.dart) edits a four-stop gradient. Run it from a local checkout:

```sh
cd example
flutter pub get
flutter run -d linux
```

See the [contributing guidelines](CONTRIBUTING.md) for development setup and checks.

---

Built for **[Focale](https://focale-editor.app)**, an advanced local image editor. Discover what these packages make possible in a real creative workflow.
