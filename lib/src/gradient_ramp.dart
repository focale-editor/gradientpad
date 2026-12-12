import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

/// Controls how colours transition between adjacent gradient stops.
enum GradientInterpolation {
  /// Interpolates in OKLab for visually even colour changes.
  perceptual,

  /// Interpolates linear-light RGB components.
  linear,

  /// Interpolates encoded RGB components without easing.
  encoded,

  /// Interpolates stop components along Photoshop's Classic spline at 100 % smoothness.
  classic,

  /// Interpolates OKLab with Photoshop's measured Smooth easing.
  smooth,

  /// Chooses the nearest stop colour, producing hard-edged bands.
  stripes;

  /// Restores a persisted interpolation name.
  static GradientInterpolation parse(Object? name) => GradientInterpolation.values.where((value) => value.name == name).firstOrNull ?? GradientInterpolation.perceptual;
}

/// Geometry and preview colour shared by packed and colour-managed stops.
abstract interface class GradientKnot {
  /// Normalized position along the ramp.
  double get position;

  /// Fraction of the following segment at which both ends contribute equally.
  double get midpoint;

  /// Packed ARGB preview.
  int get color;

  /// Authored opacity, which may have more precision than the preview.
  double get opacity;
}

/// One colour anchored at a normalized position in a gradient.
@immutable
final class GradientStop with Equatable implements GradientKnot {
  /// Neutral transition balance between this stop and the following one.
  static const double defaultMidpoint = 0.5;

  /// Lowest supported transition balance.
  static const double minMidpoint = 0.05;

  /// Highest supported transition balance.
  static const double maxMidpoint = 0.95;

  /// Position along the gradient, from zero to one.
  @override
  final double position;

  /// Packed ARGB colour at [position].
  @override
  final int color;

  /// Relative point at which this colour and the next contribute equally.
  ///
  /// The value belongs to the segment starting at this stop. It is ignored on
  /// the final stop, which has no following segment.
  @override
  final double midpoint;

  /// Creates a gradient stop.
  const GradientStop({
    required this.position,
    required this.color,
    this.midpoint = defaultMidpoint,
  });

  /// Returns a stop with the provided components replaced.
  GradientStop copyWith({double? position, int? color, double? midpoint}) => GradientStop(
    position: position ?? this.position,
    color: color ?? this.color,
    midpoint: midpoint ?? this.midpoint,
  );

  /// Normalized opacity stored in the packed swatch.
  @override
  double get opacity => ((color >> 24) & 255) / 255;

  @override
  List<Object?> get props => [position, color, midpoint];
}

/// An independently positioned opacity stop, without a quantized colour swatch.
@immutable
final class GradientOpacityStop with Equatable {
  /// Position along the gradient, from zero through one.
  final double position;

  /// Coverage at this position, from zero through one.
  final double opacity;

  /// Relative halfway point on the following opacity segment.
  final double midpoint;

  /// Creates an opacity stop.
  const GradientOpacityStop({required this.position, required this.opacity, this.midpoint = GradientStop.defaultMidpoint});

  @override
  List<Object?> get props => [position, opacity, midpoint];
}

/// An immutable, serializable colour gradient shared by editing features.
///
/// Stops are normalized, sorted and completed at zero and one. This keeps
/// rendering total over the whole input range and lets editors manipulate a
/// gradient without separately defending every consumer against malformed
/// persisted data.
@immutable
final class ColorGradient with Equatable, GradientSampler {
  /// The default black-to-white perceptual gradient.
  static const ColorGradient blackToWhite = ColorGradient._(
    [
      GradientStop(position: 0, color: 0xFF000000),
      GradientStop(position: 1, color: 0xFFFFFFFF),
    ],
    GradientInterpolation.perceptual,
  );

  /// Ordered stops spanning zero to one.
  ///
  /// Coincident stops retain their source order; their last colour wins at the
  /// exact position and their first colour ends the incoming interval.
  @override
  final List<GradientStop> stops;

  /// Independent linear opacity ramp, when imported or explicitly authored.
  ///
  /// An empty list uses the colour stops' opacity and interpolation instead.
  @override
  final List<GradientOpacityStop> opacityStops;

  /// Method used between every pair of stops.
  @override
  final GradientInterpolation interpolation;

  /// Photoshop's smoothness, from 0 through 1, or `null` for the method's default.
  final double? _smoothness;

  /// Builds a normalized gradient from arbitrary stops.
  ///
  /// [smoothness] bends classic, perceptual and linear ramps as Photoshop's
  /// Smoothness does; `null` keeps [defaultSmoothness].
  factory ColorGradient({
    required Iterable<GradientStop> stops,
    GradientInterpolation interpolation = GradientInterpolation.perceptual,
    Iterable<GradientOpacityStop> opacityStops = const [],
    double? smoothness,
  }) {
    final List<GradientOpacityStop> opacity = _normalizeOpacity(opacityStops);
    final double? normalizedSmoothness = smoothness == null || !smoothness.isFinite ? null : smoothness.clamp(0.0, 1.0);
    final List<GradientStop> normalized = _orderedStops([
      for (final GradientStop stop in stops)
        GradientStop(
          position: stop.position.isFinite ? stop.position.clamp(0.0, 1.0) : 0,
          color: stop.color & 0xFFFFFFFF,
          midpoint: _validMidpoint(stop.midpoint),
        ),
    ], (stop) => stop.position);

    // Empty and single-stop inputs still go through the opacity resampling below.
    if (normalized.isEmpty) {
      normalized.addAll(blackToWhite.stops);
    } else if (normalized.length == 1) {
      final GradientStop only = normalized.single;
      normalized
        ..clear()
        ..addAll([GradientStop(position: 0, color: only.color), GradientStop(position: 1, color: only.color)]);
    }
    if (normalized.first.position > 0) {
      normalized.insert(0, GradientStop(position: 0, color: normalized.first.color));
    }
    if (normalized.last.position < 1) {
      normalized.add(GradientStop(position: 1, color: normalized.last.color));
    }
    if (normalized.last.midpoint != GradientStop.defaultMidpoint) {
      normalized[normalized.length - 1] = normalized.last.copyWith(
        midpoint: GradientStop.defaultMidpoint,
      );
    }
    if (opacity.isNotEmpty) {
      final ColorGradient ramp = ColorGradient._(normalized, interpolation, opacity, normalizedSmoothness);
      for (int index = 0; index < normalized.length; index++) {
        final GradientStop stop = normalized[index];
        // Stops keep the authored opacity, not its rendered response.
        final double alpha = ramp.opacityAt(stop.position, response: false);
        normalized[index] = stop.copyWith(color: (stop.color & 0xffffff) | (GradientSampler._byte(alpha * 255) << 24));
      }
    }
    return ColorGradient._(List.unmodifiable(normalized), interpolation, opacity, normalizedSmoothness);
  }

  /// Creates a gradient whose stops have already been normalized.
  const ColorGradient._(this.stops, this.interpolation, [this.opacityStops = const [], this._smoothness]);

  /// Restores a gradient written by [toJson].
  factory ColorGradient.fromJson(Object? json, {ColorGradient fallback = blackToWhite}) {
    if (json is! Map) {
      return fallback;
    }
    final Object? rawStops = json['stops'];
    if (rawStops is! List) {
      return fallback;
    }
    final List<GradientStop> stops = [];
    for (final Object? rawStop in rawStops) {
      if (rawStop is! Map) {
        return fallback;
      }
      final Object? position = rawStop['position'];
      final Object? color = rawStop['color'];
      final Object? midpoint = rawStop['midpoint'];
      if (position is! num || !position.isFinite || color is! num || !color.isFinite) {
        return fallback;
      }
      if (midpoint != null && (midpoint is! num || !midpoint.isFinite)) {
        return fallback;
      }
      stops.add(
        GradientStop(
          position: position.toDouble(),
          color: color.round(),
          midpoint: midpoint is num ? midpoint.toDouble() : GradientStop.defaultMidpoint,
        ),
      );
    }
    if (stops.length < 2) {
      return fallback;
    }
    final Object? rawOpacity = json['opacityStops'];
    final List<GradientOpacityStop> opacity = [];
    if (rawOpacity != null) {
      if (rawOpacity is! List) {
        return fallback;
      }
      for (final Object? stop in rawOpacity) {
        if (stop is! Map || stop['position'] is! num || stop['opacity'] is! num || (stop['midpoint'] != null && stop['midpoint'] is! num)) {
          return fallback;
        }
        final double position = (stop['position'] as num).toDouble();
        final double value = (stop['opacity'] as num).toDouble();
        final double midpoint = (stop['midpoint'] as num?)?.toDouble() ?? GradientStop.defaultMidpoint;
        if (!position.isFinite || !value.isFinite || !midpoint.isFinite) {
          return fallback;
        }
        opacity.add(GradientOpacityStop(position: position, opacity: value, midpoint: midpoint));
      }
    }
    final Object? smoothness = json['smoothness'];
    if (smoothness != null && (smoothness is! num || !smoothness.isFinite)) {
      return fallback;
    }
    return ColorGradient(
      opacityStops: opacity,
      stops: stops,
      interpolation: GradientInterpolation.parse(json['interpolation']),
      smoothness: (smoothness as num?)?.toDouble(),
    );
  }

  /// Reverses geometry without sampling or quantizing native stop components.
  ColorGradient reversed() => ColorGradient(
    stops: [
      for (int index = stops.length - 1; index >= 0; index--)
        stops[index].copyWith(position: 1 - stops[index].position, midpoint: index == 0 ? GradientStop.defaultMidpoint : 1 - stops[index - 1].midpoint),
    ],
    opacityStops: [
      for (int index = opacityStops.length - 1; index >= 0; index--)
        GradientOpacityStop(
          opacity: opacityStops[index].opacity,
          position: 1 - opacityStops[index].position,
          midpoint: index == 0 ? GradientStop.defaultMidpoint : 1 - opacityStops[index - 1].midpoint,
        ),
    ],
    interpolation: interpolation,
    smoothness: _smoothness,
  );

  /// Smoothness used when a gradient stores none.
  ///
  /// Classic and smooth ramps use Photoshop's full smoothing; every other
  /// method uses straight segments.
  static double defaultSmoothness(GradientInterpolation interpolation) => interpolation == GradientInterpolation.classic || interpolation == GradientInterpolation.smooth ? 1 : 0;

  /// Whether [smoothness] shapes this gradient.
  ///
  /// Encoded and striped ramps are always straight. Smooth colours follow
  /// their own measured curve, so smoothness shapes only their opacity.
  bool get usesSmoothness => switch (interpolation) {
    GradientInterpolation.classic || GradientInterpolation.perceptual || GradientInterpolation.linear || GradientInterpolation.smooth => true,
    _ => false,
  };

  /// Photoshop's Smoothness, from 0 (straight segments) through 1.
  @override
  double get smoothness => usesSmoothness ? _smoothness ?? defaultSmoothness(interpolation) : 0;

  /// Replaces the colour stops while preserving the independent opacity curve and interpolation.
  ColorGradient withStops(List<GradientStop> values) => ColorGradient(stops: values, interpolation: interpolation, smoothness: _smoothness, opacityStops: opacityStops);

  /// Returns this gradient with a different [smoothness].
  ColorGradient withSmoothness(double smoothness) => smoothness.isFinite ? ColorGradient._(stops, interpolation, opacityStops, smoothness.clamp(0.0, 1.0)) : this;

  /// Returns this gradient with a different interpolation method.
  ///
  /// With an independent opacity ramp, the stops' stored alpha is resampled
  /// because the authored opacity depends on the interpolation space.
  ColorGradient withInterpolation(GradientInterpolation interpolation) => opacityStops.isEmpty
      ? ColorGradient._(stops, interpolation, opacityStops, _smoothness)
      : ColorGradient(stops: stops, interpolation: interpolation, smoothness: _smoothness, opacityStops: opacityStops);

  /// Inserts a stop, replacing one already at the same position.
  ColorGradient withAddedStop(GradientStop stop) {
    final int replaced = stops.lastIndexWhere((current) => current.position == stop.position);
    return ColorGradient(
      stops: [
        for (int index = 0; index < stops.length; index++)
          if (index != replaced) stops[index],
        stop,
      ],
      interpolation: interpolation,
      smoothness: _smoothness,
      opacityStops: opacityStops,
    );
  }

  /// Moves the stop at [index] without allowing stops to cross.
  ///
  /// Endpoint positions remain fixed so the gradient always covers its range.
  ColorGradient withMovedStop(int index, double position) {
    if (index < 0 || index >= stops.length || !position.isFinite) {
      return this;
    }
    if (index == 0 || index == stops.length - 1) {
      return this;
    }
    final double minimum = stops[index - 1].position;
    final double maximum = stops[index + 1].position;
    final List<GradientStop> updated = [...stops];
    updated[index] = updated[index].copyWith(position: position.clamp(minimum, maximum));
    // A separate opacity ramp determines the alpha stored at the new position.
    return opacityStops.isEmpty ? ColorGradient._(List.unmodifiable(updated), interpolation, opacityStops, _smoothness) : withStops(updated);
  }

  /// Moves the balance point of the segment beginning at [index].
  ///
  /// [position] is absolute in the complete gradient. The stored value stays
  /// relative to its two surrounding stops, so it follows them when either
  /// colour stop later moves.
  ColorGradient withMovedMidpoint(int index, double position) {
    if (index < 0 || index >= stops.length - 1 || !position.isFinite) {
      return this;
    }
    final GradientStop first = stops[index];
    final GradientStop second = stops[index + 1];
    final double span = second.position - first.position;
    if (span <= 1e-9) {
      return this;
    }
    final double midpoint = ((position - first.position) / span).clamp(
      GradientStop.minMidpoint,
      GradientStop.maxMidpoint,
    );
    final List<GradientStop> updated = [...stops];
    updated[index] = first.copyWith(midpoint: midpoint);
    return ColorGradient._(List.unmodifiable(updated), interpolation, opacityStops, _smoothness);
  }

  /// Sets the relative transition balance of the segment after [index].
  ColorGradient withMidpoint(int index, double midpoint) {
    if (index < 0 || index >= stops.length - 1 || !midpoint.isFinite) {
      return this;
    }
    final List<GradientStop> updated = [...stops];
    updated[index] = updated[index].copyWith(
      midpoint: midpoint.clamp(
        GradientStop.minMidpoint,
        GradientStop.maxMidpoint,
      ),
    );
    return ColorGradient._(List.unmodifiable(updated), interpolation, opacityStops, _smoothness);
  }

  /// Changes the colour of the stop at [index].
  ColorGradient withStopColor(int index, int color) {
    if (index < 0 || index >= stops.length) {
      return this;
    }
    final List<GradientStop> updated = [...stops];
    updated[index] = updated[index].copyWith(color: color & 0xFFFFFFFF);
    final ColorGradient result = ColorGradient._(List.unmodifiable(updated), interpolation, opacityStops, _smoothness);
    if (opacityStops.isEmpty) {
      return result;
    }
    final bool alphaChanged = (color >> 24 & 0xFF) != (stops[index].color >> 24 & 0xFF);
    return alphaChanged ? result.withStopOpacity(index, (color >> 24 & 0xFF) / 255) : ColorGradient(stops: updated, interpolation: interpolation, opacityStops: opacityStops, smoothness: _smoothness);
  }

  /// Changes only a stop's opacity without changing its RGB components.
  ColorGradient withStopOpacity(int index, double opacity) {
    if (index < 0 || index >= stops.length || !opacity.isFinite) {
      return this;
    }
    final GradientStop stop = stops[index];
    final double alpha = opacity.clamp(0, 1);
    if (opacityStops.isNotEmpty) {
      final bool incoming = index + 1 < stops.length && stops[index + 1].position == stop.position;
      final bool coincident = incoming || index > 0 && stops[index - 1].position == stop.position;
      final List<int> matches = [
        for (int knot = 0; knot < opacityStops.length; knot++)
          if (opacityStops[knot].position == stop.position) knot,
      ];
      final int replaced = matches.isEmpty
          ? -1
          : incoming
          ? matches.first
          : matches.last;
      final List<GradientOpacityStop> updated = [...opacityStops];
      if (coincident && matches.length < 2) {
        // A colour edge needs both alpha limits when only one side is edited.
        final double left = opacityAt(stop.position, response: false, fromLeft: true);
        final double right = opacityAt(stop.position, response: false);
        final double midpoint = replaced < 0 ? GradientStop.defaultMidpoint : opacityStops[replaced].midpoint;
        if (replaced >= 0) {
          updated.removeAt(replaced);
        }
        updated.addAll([
          GradientOpacityStop(position: stop.position, opacity: incoming ? alpha : left),
          GradientOpacityStop(position: stop.position, opacity: incoming ? right : alpha, midpoint: midpoint),
        ]);
      } else if (replaced >= 0) {
        updated[replaced] = GradientOpacityStop(position: stop.position, opacity: alpha, midpoint: opacityStops[replaced].midpoint);
      } else {
        updated.add(GradientOpacityStop(position: stop.position, opacity: alpha));
      }
      return ColorGradient(stops: stops, interpolation: interpolation, smoothness: _smoothness, opacityStops: updated);
    }
    return withStopColor(index, (stop.color & 0xffffff) | (GradientSampler._byte(alpha * 255) << 24));
  }

  /// Removes an interior stop while preserving both endpoints.
  ColorGradient withoutStopAt(int index) {
    if (index <= 0 || index >= stops.length - 1) {
      return this;
    }
    final List<GradientStop> updated = [...stops]..removeAt(index);
    return ColorGradient._(List.unmodifiable(updated), interpolation, opacityStops, _smoothness);
  }

  /// Samples a new stop at [position], before applying opacity response.
  GradientStop insertedStop(double position) => GradientStop(
    position: position,
    color: (sample(position) & 0xffffff) | (GradientSampler._byte(opacityAt(position, response: false) * 255) << 24),
  );

  /// Serializes this gradient to JSON-compatible values.
  Map<String, Object?> toJson() => {
    'interpolation': interpolation.name,
    if (_smoothness case final double smoothness) 'smoothness': smoothness,
    if (opacityStops.isNotEmpty)
      'opacityStops': [
        for (final GradientOpacityStop stop in opacityStops) {'position': stop.position, 'opacity': stop.opacity, 'midpoint': stop.midpoint},
      ],
    'stops': [
      for (final GradientStop stop in stops)
        {
          'position': stop.position,
          'color': stop.color,
          if (stop.midpoint != GradientStop.defaultMidpoint) 'midpoint': stop.midpoint,
        },
    ],
  };

  /// Sorts and validates a separate opacity ramp without merging nearby stops.
  static List<GradientOpacityStop> _normalizeOpacity(Iterable<GradientOpacityStop> stops) {
    final List<GradientOpacityStop> sorted = _orderedStops([
      for (final GradientOpacityStop stop in stops)
        GradientOpacityStop(
          position: stop.position.isFinite ? stop.position.clamp(0, 1) : 0,
          opacity: stop.opacity.isFinite ? stop.opacity.clamp(0, 1) : 1,
          midpoint: _validMidpoint(stop.midpoint),
        ),
    ], (stop) => stop.position);
    return List.unmodifiable(sorted);
  }

  /// Retains source order for coincident stops, independently of sort stability.
  static List<T> _orderedStops<T>(List<T> stops, double Function(T) position) {
    final List<(int, T)> indexed = stops.indexed.toList()
      ..sort((first, second) {
        final int order = position(first.$2).compareTo(position(second.$2));
        return order == 0 ? first.$1.compareTo(second.$1) : order;
      });
    return [for (final (int, T) entry in indexed) entry.$2];
  }

  /// Keeps valid imported midpoints beyond the editor's usual drag limits.
  static double _validMidpoint(double value) => value.isFinite
      ? value > 0 && value < 1
            ? value
            : value.clamp(GradientStop.minMidpoint, GradientStop.maxMidpoint)
      : GradientStop.defaultMidpoint;

  @override
  List<Object?> get props => [interpolation, stops, opacityStops, _smoothness];
}

/// Samples a normalized, immutable ramp, including both sides of hard edges.
///
/// A custom stop type can carry additional components for a document profile.
/// Override [sampleRgba] to use them and call the default implementation for
/// packed colours. The stops must be sorted and span zero through one.
mixin GradientSampler {
  /// Ordered colour stops, including both endpoints.
  List<GradientKnot> get stops;

  /// Optional independent opacity stops in ascending order.
  List<GradientOpacityStop> get opacityStops;

  /// Colour interpolation method.
  GradientInterpolation get interpolation;

  /// Effective smoothness in the unit interval.
  double get smoothness;

  /// Interpolates one additional process channel along the colour ramp.
  @protected
  double mixChannel(int index, double balanced, double eased, double Function(int stop) value) =>
      _bends ? _smoothedSpline(stops.length, index, balanced, smoothness, (stop) => stops[stop].position, value) : _lerp(value(index), value(index + 1), eased);

  /// Caches converted channel values only while their gradient is alive.
  static final Expando<GradientRgbStops> _cache = Expando();

  /// Progress of Photoshop's Smooth method at sixteenths of a segment.
  ///
  /// The values were measured on Photoshop 27.11 as the position along the
  /// OKLab line between two stops: the curve is the same for every colour
  /// pair, ignores Smoothness and fits no simple formula.
  static const List<double> _smoothProgress = [0, 0.0438, 0.099, 0.1644, 0.2303, 0.2988, 0.3667, 0.433, 0.4974, 0.5642, 0.6302, 0.6985, 0.7656, 0.8333, 0.8945, 0.9517, 1];

  /// Exponent of Photoshop's opacity response for perceptual and linear ramps.
  ///
  /// It was fitted to Photoshop composites within 0.015 of every
  /// 8-bit sample: opacity enters the method's space as an sRGB grey level,
  /// and the interpolated linear-light value leaves as its 0.65 power.
  static const double _opacityResponse = 0.65;

  /// Returns the absolute position of the segment balance after [index].
  double midpointPosition(int index) {
    if (index < 0 || index >= stops.length - 1) {
      return 0;
    }
    final GradientKnot first = stops[index];
    final GradientKnot second = stops[index + 1];
    return first.position + (second.position - first.position) * first.midpoint;
  }

  /// Samples a packed ARGB colour at normalized [position].
  int sample(double position, {bool fromLeft = false}) {
    final (double red, double green, double blue, double alpha) = sampleRgba(position, fromLeft: fromLeft);
    return (_byte(alpha * 255) << 24) | (_byte(red * 255) << 16) | (_byte(green * 255) << 8) | _byte(blue * 255);
  }

  /// Samples straight floating RGBA without quantizing intermediate colours.
  ///
  /// At a discontinuity, [fromLeft] selects its incoming limit without shifting
  /// the sample position. The default selects the last stop at that position.
  (double, double, double, double) sampleRgba(double position, {bool fromLeft = false}) {
    final (int index, double balanced) = segmentAt(position, fromLeft: fromLeft);
    final GradientKnot first = stops[index];
    final GradientKnot second = stops[index + 1];
    if (interpolation == GradientInterpolation.stripes) {
      final GradientKnot stop = balanced < 0.5 || fromLeft && balanced == 0.5 ? first : second;
      final int color = stop.color;
      return (_channel(color, 16) / 255, _channel(color, 8) / 255, _channel(color, 0) / 255, sampleOpacity(position, fromLeft: fromLeft));
    }

    final double eased = easeFraction(balanced);
    final double alpha = sampleOpacity(position, fromLeft: fromLeft);
    if (_bends) {
      // Smoothed segments depend on neighbouring stops, resolved once.
      final (double red, double green, double blue) = mixRgb(_cache[this] ??= GradientRgbStops._packed(this), index, balanced, eased);
      return (red, green, blue, alpha);
    }
    final (double, double, double) rgb = switch (interpolation) {
      GradientInterpolation.perceptual || GradientInterpolation.smooth => _mixOklab(first.color, second.color, eased),
      GradientInterpolation.linear => _mixLinear(first.color, second.color, eased),
      GradientInterpolation.encoded || GradientInterpolation.classic => _mixEncoded(first.color, second.color, eased),
      GradientInterpolation.stripes => throw StateError('Stripes are handled before interpolation.'),
    };
    return (rgb.$1 / 255, rgb.$2 / 255, rgb.$3 / 255, alpha);
  }

  /// Mixes the resolved stops around [index] in [interpolation]'s space.
  ///
  /// [balanced] is the midpoint-balanced fraction and [eased] its eased form.
  @protected
  (double, double, double) mixRgb(GradientRgbStops resolved, int index, double balanced, double eased) => switch (interpolation) {
    GradientInterpolation.perceptual when _bends => _oklabToWorking(_splineTriple(index, balanced, (stop) => resolved.oklab[stop])),
    GradientInterpolation.perceptual || GradientInterpolation.smooth => _oklabToWorking(_lerpTriple(resolved.oklab[index], resolved.oklab[index + 1], eased)),
    GradientInterpolation.linear when _bends => _encodeTriple(_splineTriple(index, balanced, (stop) => resolved.linearLight[stop])),
    GradientInterpolation.linear => _mixWorkingLinear(resolved.working[index], resolved.working[index + 1], eased),
    GradientInterpolation.classic when _bends => _splineTriple(index, balanced, (stop) => resolved.working[stop]),
    _ => _lerpTriple(resolved.working[index], resolved.working[index + 1], eased),
  };

  /// Whether [smoothness] bends colour segments through their neighbouring stops.
  bool get _bends => interpolation != GradientInterpolation.smooth && smoothness > 0;

  /// Applies [_smoothedSpline] to each channel of the colour stops' [values].
  (double, double, double) _splineTriple(int index, double balanced, (double, double, double) Function(int stop) values) => (
    _smoothedSpline(stops.length, index, balanced, smoothness, (stop) => stops[stop].position, (stop) => values(stop).$1),
    _smoothedSpline(stops.length, index, balanced, smoothness, (stop) => stops[stop].position, (stop) => values(stop).$2),
    _smoothedSpline(stops.length, index, balanced, smoothness, (stop) => stops[stop].position, (stop) => values(stop).$3),
  );

  /// Encodes linear-light working RGB.
  static (double, double, double) _encodeTriple((double, double, double) linear) => (
    _Transfer.encodeSrgb(linear.$1),
    _Transfer.encodeSrgb(linear.$2),
    _Transfer.encodeSrgb(linear.$3),
  );

  /// Photoshop's Smoothness applied to one channel, in the method's space.
  ///
  /// [smoothness] blends a straight segment with a Catmull-Rom spline through
  /// the values of [count] knots: inner tangents come from the neighbouring
  /// knots and both ends use half the chord slope. The result stays within
  /// the segment's two values, so a flat segment never dips. This is the model
  /// fitted to Photoshop composites; a two-knot ramp at full
  /// smoothness reaches `t + (smoothstep(t) - t) / 2`.
  static double _smoothedSpline(int count, int index, double balanced, double smoothness, double Function(int knot) position, double Function(int knot) value) {
    final double first = value(index);
    final double second = value(index + 1);
    final double straight = _lerp(first, second, balanced);
    if (smoothness <= 0) {
      return straight;
    }
    final double span = position(index + 1) - position(index);
    if (span <= 0) {
      return straight;
    }

    /// Monotone tangent at stop [knot], ignoring a hard-edge neighbour.
    double tangent(int knot) {
      // A coincident neighbor is the other side of a hard edge. Its color must
      // not influence the tangent of this positive-width interval.
      if (knot > 0 && position(knot - 1) == position(knot) || knot + 1 < count && position(knot + 1) == position(knot)) {
        return (second - first) / span / 2;
      }
      final bool end = knot == 0 || knot == count - 1;
      final int before = knot == 0 ? 0 : (knot == count - 1 ? count - 2 : knot - 1);
      final int after = knot == count - 1 ? count - 1 : knot + 1;
      final double distance = position(after) - position(before);
      final double slope = distance == 0 ? 0 : (value(after) - value(before)) / distance;
      return end ? slope / 2 : slope;
    }

    final double square = balanced * balanced;
    final double cube = square * balanced;
    final double spline = (2 * cube - 3 * square + 1) * first + (cube - 2 * square + balanced) * span * tangent(index) + (3 * square - 2 * cube) * second + (cube - square) * span * tangent(index + 1);
    final double bent = straight + (spline - straight) * smoothness;
    return first.isFinite && second.isFinite ? bent.clamp(math.min(first, second), math.max(first, second)) : bent;
  }

  /// Sorted endpoints, stops and midpoints of the colour and opacity pieces.
  ///
  /// Duplicate positions belong to one boundary. Sampling its incoming and
  /// outgoing limits separately retains a hard edge without an epsilon shift.
  List<double> get samplingBoundaries => {
    0.0,
    1.0,
    for (final GradientKnot stop in stops) stop.position,
    for (int index = 0; index < stops.length - 1; index++) midpointPosition(index),
    for (final GradientOpacityStop stop in opacityStops) stop.position,
    for (int index = 0; index < opacityStops.length - 1; index++) opacityStops[index].position + (opacityStops[index + 1].position - opacityStops[index].position) * opacityStops[index].midpoint,
  }.toList()..sort();

  /// Sampling locations that retain short intervals and both sides of a jump.
  ///
  /// Pass each location's `fromLeft` flag to the corresponding sample method.
  /// [stepsPerInterval] applies separately between consecutive stops or
  /// midpoints; the final outgoing endpoint also controls clamped extension.
  Iterable<({double position, bool fromLeft})> sampleLocations({int stepsPerInterval = 16}) sync* {
    if (stepsPerInterval < 1) {
      throw ArgumentError.value(stepsPerInterval, 'stepsPerInterval', 'Must be positive.');
    }
    final List<double> boundaries = samplingBoundaries;
    for (int index = 0; index < boundaries.length - 1; index++) {
      final double start = boundaries[index];
      final double end = boundaries[index + 1];
      for (int step = 0; step <= stepsPerInterval; step++) {
        yield (position: step == stepsPerInterval ? end : start + (end - start) * step / stepsPerInterval, fromLeft: step == stepsPerInterval);
      }
    }
    yield (position: 1, fromLeft: false);
  }

  /// The index of the stop starting [position]'s segment, and its balanced fraction.
  @protected
  (int, double) segmentAt(double position, {bool fromLeft = false}) {
    final double clamped = position.isFinite ? position.clamp(0.0, 1.0) : 0;
    if (fromLeft && clamped <= stops.first.position) {
      return (0, 0);
    }
    int index = 0;
    int upper = stops.length - 1;
    // Upper bound selects the outgoing stop at an exact hard edge. Lower bound
    // selects the incoming side when a renderer explicitly requests its limit.
    while (upper - index > 1) {
      final int middle = (index + upper) >> 1;
      if (stops[middle].position < clamped || !fromLeft && stops[middle].position == clamped) {
        index = middle;
      } else {
        upper = middle;
      }
    }

    final GradientKnot first = stops[index];
    final GradientKnot second = stops[index + 1];
    final double span = second.position - first.position;
    final double fraction = span <= 0 ? 1 : ((clamped - first.position) / span).clamp(0.0, 1.0);
    if (span > 0 && clamped == first.position + span * first.midpoint) {
      return (index, 0.5);
    }
    return (index, _balanceFraction(fraction, first.midpoint));
  }

  /// Applies [interpolation]'s easing to a balanced fraction.
  ///
  /// Smoothed ramps are not a common easing: [_smoothedSpline] bends each
  /// channel from its neighbouring stops instead.
  @protected
  double easeFraction(double balanced) => switch (interpolation) {
    GradientInterpolation.smooth => _smoothEase(balanced),
    _ => balanced,
  };

  /// Interpolates [_smoothProgress] at a balanced fraction.
  static double _smoothEase(double balanced) {
    final double scaled = balanced.clamp(0.0, 1.0) * 16;
    final int index = math.min(scaled.floor(), 15);
    return _lerp(_smoothProgress[index], _smoothProgress[index + 1], scaled - index);
  }

  /// Interpolates extended working RGB in linear light.
  static (double, double, double) _mixWorkingLinear((double, double, double) first, (double, double, double) second, double fraction) => (
    _Transfer.encodeSrgb(_lerp(_Transfer.linearizeSrgb(first.$1), _Transfer.linearizeSrgb(second.$1), fraction)),
    _Transfer.encodeSrgb(_lerp(_Transfer.linearizeSrgb(first.$2), _Transfer.linearizeSrgb(second.$2), fraction)),
    _Transfer.encodeSrgb(_lerp(_Transfer.linearizeSrgb(first.$3), _Transfer.linearizeSrgb(second.$3), fraction)),
  );

  /// Interpolates each component of two triples.
  static (double, double, double) _lerpTriple((double, double, double) first, (double, double, double) second, double fraction) => (
    _lerp(first.$1, second.$1, fraction),
    _lerp(first.$2, second.$2, fraction),
    _lerp(first.$3, second.$3, fraction),
  );

  /// Extended working RGB in OKLab, without bounding wide-gamut values.
  static (double, double, double) _workingToOklab((double, double, double) rgb) {
    final double red = _Transfer.linearizeSrgb(rgb.$1);
    final double green = _Transfer.linearizeSrgb(rgb.$2);
    final double blue = _Transfer.linearizeSrgb(rgb.$3);
    final double long = _signedCbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue);
    final double medium = _signedCbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue);
    final double short = _signedCbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue);
    return (
      0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short,
      1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short,
      0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short,
    );
  }

  /// Converts an OKLab colour back to extended working RGB, without bounding it.
  static (double, double, double) _oklabToWorking((double, double, double) lab) {
    final (double lightness, double greenRed, double blueYellow) = lab;
    final double long = lightness + 0.3963377774 * greenRed + 0.2158037573 * blueYellow;
    final double medium = lightness - 0.1055613458 * greenRed - 0.0638541728 * blueYellow;
    final double short = lightness - 0.0894841775 * greenRed - 1.2914855480 * blueYellow;
    final double longCubed = long * long * long;
    final double mediumCubed = medium * medium * medium;
    final double shortCubed = short * short * short;
    return (
      _Transfer.encodeSrgb(4.0767416621 * longCubed - 3.3077115913 * mediumCubed + 0.2309699292 * shortCubed),
      _Transfer.encodeSrgb(-1.2684380046 * longCubed + 2.6097574011 * mediumCubed - 0.3413193965 * shortCubed),
      _Transfer.encodeSrgb(-0.0041960863 * longCubed - 0.7034186147 * mediumCubed + 1.7076147010 * shortCubed),
    );
  }

  /// A cube root that keeps the sign of negative wide-gamut values.
  static double _signedCbrt(double value) => value.sign * math.pow(value.abs(), 1 / 3).toDouble();

  /// Samples the rendered opacity, from a separate ramp when one exists.
  ///
  /// Both ramps follow [interpolation]'s curve, as Photoshop smooths opacity
  /// with its colours, so coupled and independent stops sample identically.
  /// Perceptual and linear ramps also apply Photoshop's opacity response, so
  /// an authored 60 % renders near 47 % there.
  double sampleOpacity(double position, {bool fromLeft = false}) => opacityAt(position, response: true, fromLeft: fromLeft);

  /// Interpolates opacity, as rendered with [response] or as an authored
  /// stop value that renders the same without it.
  @protected
  double opacityAt(double position, {required bool response, bool fromLeft = false}) {
    if (opacityStops.isEmpty) {
      final (int index, double balanced) = segmentAt(position, fromLeft: fromLeft);
      return _interpolateOpacity(stops.length, index, balanced, (stop) => stops[stop].position, (stop) => stops[stop].opacity, response: response, fromLeft: fromLeft);
    }
    final double clamped = position.isFinite ? position.clamp(0, 1) : 0;
    if (clamped < opacityStops.first.position || fromLeft && clamped == opacityStops.first.position || opacityStops.length == 1) {
      return response && _respondsToOpacity ? _opacityOut(_opacityIn(opacityStops.first.opacity)) : opacityStops.first.opacity;
    }
    int lower = 0;
    int upper = opacityStops.length - 1;
    if (clamped > opacityStops[upper].position || !fromLeft && clamped == opacityStops[upper].position) {
      return response && _respondsToOpacity ? _opacityOut(_opacityIn(opacityStops[upper].opacity)) : opacityStops[upper].opacity;
    }
    while (upper - lower > 1) {
      final int middle = (lower + upper) >> 1;
      if (opacityStops[middle].position < clamped || !fromLeft && opacityStops[middle].position == clamped) {
        lower = middle;
      } else {
        upper = middle;
      }
    }
    final GradientOpacityStop first = opacityStops[lower];
    final GradientOpacityStop second = opacityStops[upper];
    final double span = second.position - first.position;
    final double fraction = span == 0 ? 1 : (clamped - first.position) / span;
    return _interpolateOpacity(
      opacityStops.length,
      lower,
      span > 0 && clamped == first.position + span * first.midpoint ? 0.5 : _balanceFraction(fraction, first.midpoint),
      (stop) => opacityStops[stop].position,
      (stop) => opacityStops[stop].opacity,
      response: response,
      fromLeft: fromLeft,
    );
  }

  /// Whether rendered opacity passes through Photoshop's perceptual or
  /// linear opacity response.
  bool get _respondsToOpacity => interpolation == GradientInterpolation.perceptual || interpolation == GradientInterpolation.linear;

  /// Maps an authored opacity into the space its ramp interpolates.
  double _opacityIn(double opacity) {
    final double linear = _Transfer.linearizeSrgb(opacity.clamp(0.0, 1.0));
    return interpolation == GradientInterpolation.perceptual ? math.pow(linear, 1 / 3).toDouble() : linear;
  }

  /// Maps an interpolated value back to the authored opacity it stands for.
  double _opacityAuthored(double value) {
    final double linear = interpolation == GradientInterpolation.perceptual ? math.pow(math.max(value, 0.0), 3).toDouble() : value;
    return _Transfer.encodeSrgb(linear.clamp(0.0, 1.0));
  }

  /// Maps an interpolated value back to the rendered opacity.
  double _opacityOut(double value) {
    final double linear = interpolation == GradientInterpolation.perceptual ? math.pow(math.max(value, 0.0), 3).toDouble() : value;
    return math.pow(linear.clamp(0.0, 1.0), _opacityResponse).toDouble();
  }

  /// Interpolates opacity knots exactly as the colour channels of a segment.
  ///
  /// Perceptual and linear knots interpolate in their method's space; [response]
  /// then applies Photoshop's opacity response, or maps back to an authored value.
  double _interpolateOpacity(int count, int index, double balanced, double Function(int knot) position, double Function(int knot) opacity, {required bool response, bool fromLeft = false}) =>
      switch (interpolation) {
        GradientInterpolation.perceptual || GradientInterpolation.linear => switch (_smoothedSpline(count, index, balanced, smoothness, position, (knot) => _opacityIn(opacity(knot)))) {
          final double value when response => _opacityOut(value),
          final double value => _opacityAuthored(value),
        },
        // Smooth was not measured for opacity; it keeps the classic curve.
        GradientInterpolation.classic || GradientInterpolation.smooth => _smoothedSpline(count, index, balanced, smoothness, position, opacity),
        GradientInterpolation.stripes => opacity(balanced < 0.5 || fromLeft && balanced == 0.5 ? index : index + 1),
        _ => _lerp(opacity(index), opacity(index + 1), easeFraction(balanced)),
      };

  /// Maps [fraction] so an even mix occurs at [midpoint].
  static double _balanceFraction(double fraction, double midpoint) {
    if (fraction <= midpoint) {
      return fraction / midpoint * 0.5;
    }
    return 0.5 + (fraction - midpoint) / (1 - midpoint) * 0.5;
  }

  /// Interpolates encoded RGB values directly.
  static (double, double, double) _mixEncoded(int first, int second, double fraction) => (
    _lerp(_channel(first, 16), _channel(second, 16), fraction),
    _lerp(_channel(first, 8), _channel(second, 8), fraction),
    _lerp(_channel(first, 0), _channel(second, 0), fraction),
  );

  /// Interpolates packed colours with the shared extended linear-light math.
  static (double, double, double) _mixLinear(int first, int second, double fraction) => _byteRgb(_mixWorkingLinear(_workingRgb(first), _workingRgb(second), fraction));

  /// Interpolates packed colours with the shared extended OKLab math.
  static (double, double, double) _mixOklab(int first, int second, double fraction) =>
      _byteRgb(_oklabToWorking(_lerpTriple(_workingToOklab(_workingRgb(first)), _workingToOklab(_workingRgb(second)), fraction)));

  /// Reads normalized working RGB at the packed-colour boundary.
  static (double, double, double) _workingRgb(int color) => (_channel(color, 16) / 255, _channel(color, 8) / 255, _channel(color, 0) / 255);

  /// Scales working RGB for the byte sampler without clipping or rounding it.
  static (double, double, double) _byteRgb((double, double, double) rgb) => (rgb.$1 * 255, rgb.$2 * 255, rgb.$3 * 255);

  /// Reads one byte channel from a packed ARGB colour.
  static double _channel(int color, int shift) => ((color >> shift) & 0xFF).toDouble();

  /// Interpolates two scalar values.
  static double _lerp(double first, double second, double fraction) => first + (second - first) * fraction;

  /// Converts a clamped component to a byte.
  static int _byte(double value) => value.round().clamp(0, 255);
}

/// Caches conversions of extended sRGB swatches for repeated interpolation.
final class GradientRgbStops {
  /// Encoded red, green and blue components in the unit interval.
  final List<(double, double, double)> working;

  /// Each stop's linear-light working RGB, for smoothed linear interpolation.
  late final List<(double, double, double)> linearLight = [
    for (final (double red, double green, double blue) in working) (_Transfer.linearizeSrgb(red), _Transfer.linearizeSrgb(green), _Transfer.linearizeSrgb(blue)),
  ];

  /// Each stop's OKLab coordinates, for perceptual interpolation.
  late final List<(double, double, double)> oklab = [for (final (double, double, double) rgb in working) GradientSampler._workingToOklab(rgb)];

  /// Stores extended working RGB triples in the same order as the colour stops.
  GradientRgbStops(Iterable<(double, double, double)> colors) : working = List.unmodifiable(colors);

  /// Decodes the input stops into normalized channels.
  GradientRgbStops._packed(GradientSampler gradient) : working = [for (final GradientKnot stop in gradient.stops) GradientSampler._workingRgb(stop.color)];
}

/// Extended sRGB transfer functions shared by the interpolation modes.
abstract final class _Transfer {
  /// Decodes an sRGB component to linear light.
  static double linearizeSrgb(double value) {
    final double finite = value.isFinite ? value : 0;
    return finite.abs() <= 0.04045 ? finite / 12.92 : finite.sign * math.pow((finite.abs() + 0.055) / 1.055, 2.4).toDouble();
  }

  /// Compands one linear sRGB component while preserving finite HDR values.
  static double encodeSrgb(double value) {
    final double finite = value.isFinite ? value : 0;
    return finite.abs() <= 0.0031308 ? 12.92 * finite : finite.sign * (1.055 * math.pow(finite.abs(), 1 / 2.4).toDouble() - 0.055);
  }
}
