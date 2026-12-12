import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gradientpad/gradientpad.dart';
import 'package:material_ui/material_ui.dart';

/// Exercises gradient sampling, editing and the editor widget.
void main() {
  test('coincident stops keep distinct incoming and outgoing limits', () {
    final ColorGradient ramp = ColorGradient(stops: const [GradientStop(position: 0.5, color: 0xffff0000), GradientStop(position: 0.5, color: 0xff0000ff)]);
    expect(ramp.sample(0.5, fromLeft: true), 0xffff0000);
    expect(ramp.sample(0.5), 0xff0000ff);
    expect(ramp.reversed().sample(0.5), 0xffff0000);
    expect(ramp.stops.clear, throwsUnsupportedError);
  });
  test('interpolation stays finite across sharp edges and JSON restores the ramp', () {
    for (final GradientInterpolation mode in GradientInterpolation.values) {
      final ColorGradient ramp = ColorGradient(
        stops: const [GradientStop(position: 0, color: 0xffed0035, midpoint: 0.36), GradientStop(position: 0.38, color: 0x804d8aff), GradientStop(position: 1, color: 0xffcbd6da)],
        opacityStops: const [GradientOpacityStop(position: 0, opacity: 0.2), GradientOpacityStop(position: 1, opacity: 0.86)],
        interpolation: mode,
        smoothness: 0.7,
      );
      final ColorGradient copy = ColorGradient.fromJson(jsonDecode(jsonEncode(ramp.toJson())));
      expect(copy, ramp);
      for (final ({bool fromLeft, double position}) location in ramp.sampleLocations()) {
        expect(ramp.sample(location.position, fromLeft: location.fromLeft), copy.sample(location.position, fromLeft: location.fromLeft));
      }
      expect(ramp.withMovedStop(0, 0.3), ramp);
      expect(ramp.withMovedStop(1, -1).stops[1].position, 0);
      expect(ramp.withMidpoint(0, 0.999).stops.first.midpoint, 0.95);
    }
  });
  test('encoded and linear light preserve distinct interpolation behavior', () {
    expect(ColorGradient.blackToWhite.withInterpolation(.encoded).sample(0.5), 0xff808080);
    expect(ColorGradient.blackToWhite.withInterpolation(.linear).sample(0.5), 0xffbcbcbc);
  });
  test('moving a stop resamples its alpha from an independent opacity ramp', () {
    final ColorGradient ramp = ColorGradient(
      stops: const [GradientStop(position: 0, color: 0xff000000), GradientStop(position: 0.5, color: 0xff808080), GradientStop(position: 1, color: 0xffffffff)],
      opacityStops: const [GradientOpacityStop(position: 0, opacity: 0), GradientOpacityStop(position: 1, opacity: 1)],
      interpolation: .encoded,
    );
    expect(ramp.stops[1].opacity, closeTo(0.5, 1 / 255));
    expect(ramp.withMovedStop(1, 0.8).stops[1].opacity, closeTo(0.8, 1 / 255));
  });
  test('a single stop takes its alpha from an independent opacity ramp', () {
    final ColorGradient ramp = ColorGradient(
      stops: const [GradientStop(position: 0.3, color: 0xffff0000)],
      opacityStops: const [GradientOpacityStop(position: 0, opacity: 0.2), GradientOpacityStop(position: 1, opacity: 0.2)],
    );
    expect(ramp.stops.map((stop) => stop.color >> 24), [51, 51]);
    expect(ColorGradient.fromJson(jsonDecode(jsonEncode(ramp.toJson()))), ramp);
  });
  testWidgets('insert, recolor, drag, reverse and delete a stop', (tester) async {
    ColorGradient value = ColorGradient.blackToWhite;
    int count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => GradientEditor(value: value, onChanged: (next) => update(() => value = next), onChangeEnd: () => count++),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(400, 25));
    await tester.pump();
    expect(value.stops.length, 3);
    await tester.enterText(find.byType(TextFormField).last, '110');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(value.stops[1].position, 0.5);
    expect(count, 1);
    await tester.enterText(find.byType(TextFormField).last, '50');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '50.00'), findsOneWidget);
    expect(count, 1);
    await tester.enterText(find.byType(TextFormField).first, 'aa22ff');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(value.stops[1].color, 0xffaa22ff);
    await tester.dragFrom(const Offset(400, 61), const Offset(100, 0));
    await tester.pump();
    expect(value.stops[1].position, greaterThan(0.6));
    await tester.tap(find.byTooltip('Reverse gradient'));
    await tester.pump();
    expect(value.stops[1].position, lessThan(0.4));
    await tester.tap(find.byTooltip('Remove stop'));
    await tester.pump();
    expect(value.stops.length, 2);
    expect(count, 5);
  });
}
