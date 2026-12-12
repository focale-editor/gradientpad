import 'package:gradientpad/src/gradient_ramp.dart';
import 'package:material_ui/material_ui.dart';

/// Localized labels for the gradient controls.
@immutable
class GradientLabels {
  /// Name used in the stop selector.
  final String stop;

  /// Hex color field.
  final String color;

  /// Alpha slider.
  final String opacity;

  /// Position in percent.
  final String position;

  /// Segment midpoint.
  final String midpoint;

  /// Interpolation smoothing amount.
  final String smoothness;

  /// Insertion command.
  final String add;

  /// Deletion command.
  final String remove;

  /// Direction reversal.
  final String reverse;

  /// Display names keyed by interpolation mode.
  final Map<GradientInterpolation, String> methodNames;

  /// Replaces any subset of the default captions.
  const GradientLabels({
    this.stop = 'Stop',
    this.color = 'Color',
    this.opacity = 'Opacity',
    this.position = 'Position',
    this.midpoint = 'Midpoint',
    this.smoothness = 'Smoothness',
    this.add = 'Add stop',
    this.remove = 'Remove stop',
    this.reverse = 'Reverse gradient',
    this.methodNames = const {},
  });
}

/// Edits sRGB color stops without storing the host's undo history.
///
/// Tapping the strip samples a new stop. The stop selector exposes coincident
/// stops individually, including both sides of a hard edge.
class GradientEditor extends StatefulWidget {
  /// Current immutable gradient.
  final ColorGradient value;

  /// Receives each live edit. Rebuild with the returned value.
  final ValueChanged<ColorGradient> onChanged;

  /// Marks the end of one user edit, including a continuous drag.
  final VoidCallback? onChangeEnd;

  /// Text used by controls and tooltips.
  final GradientLabels labels;

  /// Optional replacement for the RGB hex input, e.g. a palette button.
  final Widget Function(BuildContext, Color, ValueChanged<Color>)? colorBuilder;

  /// Creates a controlled gradient editor.
  const GradientEditor({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.labels = const GradientLabels(),
    this.colorBuilder,
  });

  @override
  State<GradientEditor> createState() => _GradientEditorState();
}

/// Tracks selection independently of the document's color values.
class _GradientEditorState extends State<GradientEditor> {
  /// Distance, in logical pixels, within which a pointer grabs a stop handle.
  static const double _grabRadius = 12;

  /// Index into the current stop list.
  int _index = 0;

  /// Active drag index, if the pointer started on a movable stop.
  int? _moving;

  /// Latest gradient, including edits reported since the last rebuild.
  late ColorGradient _live = widget.value;

  @override
  void didUpdateWidget(GradientEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _live = widget.value;
    if (_index >= _live.stops.length) {
      _index = _live.stops.length - 1;
    }
    if (oldWidget.value.stops.length != _live.stops.length) {
      _moving = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final GradientLabels labels = widget.labels;
    final GradientStop stop = _live.stops[_index];
    final bool interior = _index > 0 && _index < _live.stops.length - 1;
    final bool segment = _index < _live.stops.length - 1 && stop.position < _live.stops[_index + 1].position;
    final Color color = Color(stop.color);
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double width = constraints.maxWidth;
              return MouseRegion(
                cursor: SystemMouseCursors.precise,
                child: GestureDetector(
                  behavior: .opaque,
                  excludeFromSemantics: true,
                  dragStartBehavior: .down,
                  onTapUp: (event) {
                    final int? target = _near(event.localPosition.dx, width);
                    if (target == null) {
                      _insert(event.localPosition.dx / width);
                    } else {
                      setState(() => _index = target);
                    }
                  },
                  onHorizontalDragStart: (event) {
                    final int? target = _near(event.localPosition.dx, width);
                    if (target == null) {
                      return;
                    }
                    setState(() => _index = target);
                    if (target > 0 && target < _live.stops.length - 1) {
                      _moving = target;
                    }
                  },
                  onHorizontalDragUpdate: (event) {
                    final int? moving = _moving;
                    if (moving != null) {
                      _publish(_live.withMovedStop(moving, event.localPosition.dx / width));
                    }
                  },
                  onHorizontalDragEnd: (_) => _finish(),
                  onHorizontalDragCancel: _finish,
                  child: CustomPaint(size: const Size.fromHeight(76), painter: _RampPainter(_live, _index, Theme.of(context).colorScheme.primary)),
                ),
              );
            },
          ),
        ),
        Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 8,
          children: [
            DropdownButton<int>(
              value: _index,
              items: [for (int index = 0; index < _live.stops.length; index++) DropdownMenuItem(value: index, child: Text('${labels.stop} ${index + 1}'))],
              onChanged: (index) {
                if (index != null) {
                  setState(() => _index = index);
                }
              },
            ),
            Row(
              mainAxisSize: .min,
              children: [
                IconButton(tooltip: labels.add, onPressed: _add, icon: const Icon(Icons.add)),
                IconButton(
                  tooltip: labels.remove,
                  onPressed: interior ? () => _apply(_live.withoutStopAt(_index), select: _index - 1) : null,
                  icon: const Icon(Icons.remove),
                ),
                IconButton(
                  tooltip: labels.reverse,
                  onPressed: () => _apply(_live.reversed(), select: _live.stops.length - 1 - _index),
                  icon: const Icon(Icons.swap_horiz),
                ),
              ],
            ),
            DropdownButton<GradientInterpolation>(
              value: _live.interpolation,
              items: [for (final GradientInterpolation mode in GradientInterpolation.values) DropdownMenuItem(value: mode, child: Text(labels.methodNames[mode] ?? mode.name))],
              onChanged: (mode) {
                if (mode != null) {
                  _apply(_live.withInterpolation(mode));
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 150,
              child: widget.colorBuilder?.call(context, color, _recolor) ?? _HexField(label: labels.color, color: color, onChanged: _recolor),
            ),
            SizedBox(
              width: 128,
              child: _CommitField(
                text: (stop.position * 100).toStringAsFixed(2),
                enabled: interior,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: labels.position, suffixText: '%', border: const OutlineInputBorder(), isDense: true),
                validator: (text) => _percent(text) == null ? '0 – 100' : null,
                onCommit: (text) {
                  final double? percent = _percent(text);
                  if (percent == null) {
                    return false;
                  }
                  _apply(_live.withMovedStop(_index, percent / 100));
                  return true;
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Amount(label: labels.opacity, value: stop.opacity, onChanged: (opacity) => _publish(_live.withStopOpacity(_index, opacity)), onEnd: widget.onChangeEnd),
        if (segment)
          _Amount(
            label: labels.midpoint,
            value: stop.midpoint,
            min: GradientStop.minMidpoint,
            max: GradientStop.maxMidpoint,
            onChanged: (midpoint) => _publish(_live.withMidpoint(_index, midpoint)),
            onEnd: widget.onChangeEnd,
          ),
        if (_live.usesSmoothness) _Amount(label: labels.smoothness, value: _live.smoothness, onChanged: (smoothness) => _publish(_live.withSmoothness(smoothness)), onEnd: widget.onChangeEnd),
      ],
    );
  }

  /// Records [next] as the latest value before notifying the owner.
  void _publish(ColorGradient next) {
    _live = next;
    widget.onChanged(next);
  }

  /// Applies a discrete edit and optionally changes selection.
  void _apply(ColorGradient next, {int? select}) {
    if (select != null) {
      setState(() => _index = select);
    }
    if (next == _live) {
      return;
    }
    _publish(next);
    widget.onChangeEnd?.call();
  }

  /// Replaces the selected stop's color.
  void _recolor(Color color) => _apply(_live.withStopColor(_index, color.toARGB32()));

  /// Finds the nearest visible handle within [_grabRadius].
  int? _near(double x, double width) {
    int? nearest;
    double nearestDistance = _grabRadius;
    for (int index = 0; index < _live.stops.length; index++) {
      final double distance = (_live.stops[index].position * width - x).abs();
      if (distance <= nearestDistance) {
        nearest = index;
        nearestDistance = distance;
      }
    }
    return nearest;
  }

  /// Adds a sampled stop without disturbing an existing hard edge.
  void _insert(double position) {
    final double clamped = position.clamp(0, 1);
    final int found = _live.stops.indexWhere((stop) => stop.position == clamped);
    if (found >= 0) {
      setState(() => _index = found);
      return;
    }
    final ColorGradient next = _live.withAddedStop(_live.insertedStop(clamped));
    _apply(next, select: next.stops.indexWhere((stop) => stop.position == clamped));
  }

  /// Chooses the following segment, then the first remaining nonempty gap.
  void _add() {
    final List<GradientStop> stops = _live.stops;
    for (int offset = 0; offset < stops.length - 1; offset++) {
      final int index = (_index + offset) % (stops.length - 1);
      if (stops[index + 1].position > stops[index].position) {
        _insert((stops[index + 1].position + stops[index].position) / 2);
        return;
      }
    }
  }

  /// Closes an undo group once when a pointer stops moving a handle.
  void _finish() {
    if (_moving != null) {
      _moving = null;
      widget.onChangeEnd?.call();
    }
  }

  /// Reads a percentage between 0 and 100 with either decimal separator.
  static double? _percent(String? text) {
    final double? value = double.tryParse((text ?? '').trim().replaceAll(',', '.'));
    return value != null && value.isFinite && value >= 0 && value <= 100 ? value : null;
  }
}

/// Text field that reports its content on Enter or when it loses focus.
class _CommitField extends StatefulWidget {
  /// Text representing the current model value.
  final String text;

  /// Whether the field accepts edits.
  final bool enabled;

  /// Keyboard requested on touch devices.
  final TextInputType? keyboardType;

  /// Label, prefix and border of the field.
  final InputDecoration decoration;

  /// Explains invalid text while the user types.
  final FormFieldValidator<String> validator;

  /// Applies [text] and returns whether it was accepted.
  final bool Function(String text) onCommit;

  /// Creates a field that commits complete values only.
  const _CommitField({
    required this.text,
    required this.decoration,
    required this.validator,
    required this.onCommit,
    this.enabled = true,
    this.keyboardType,
  });

  @override
  State<_CommitField> createState() => _CommitFieldState();
}

/// Keeps the typed text until it is committed or replaced by the model.
class _CommitFieldState extends State<_CommitField> {
  /// Text being edited.
  late final TextEditingController _controller = TextEditingController(text: widget.text);

  /// Detects focus loss to commit pending text.
  final FocusNode _focusNode = FocusNode();

  /// Text already reported, so Enter followed by focus loss commits once.
  late String _committedText = widget.text;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_CommitField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _controller.text = _committedText = widget.text;
    }
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: _controller,
    focusNode: _focusNode,
    enabled: widget.enabled,
    autocorrect: false,
    keyboardType: widget.keyboardType,
    decoration: widget.decoration,
    autovalidateMode: .onUserInteraction,
    validator: widget.validator,
    onFieldSubmitted: (_) => _submit(),
  );

  /// Commits pending text when the field loses focus.
  void _onFocusChanged() {
    if (!_focusNode.hasFocus) {
      _submit();
    }
  }

  /// Reports changed text once, or restores the model text when rejected.
  void _submit() {
    final String text = _controller.text;
    if (text == _committedText) {
      return;
    }
    if (!widget.onCommit(text)) {
      _controller.text = _committedText;
      return;
    }
    _committedText = text;
    // An unchanged or clamped value does not rebuild the field; show the
    // model's own text once the owner has had a frame to respond.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _controller.text == text) {
          _controller.text = _committedText = widget.text;
        }
      })
      ..ensureVisualUpdate();
  }
}

/// Preserves opacity while replacing RGB components.
class _HexField extends StatelessWidget {
  /// Visible label.
  final String label;

  /// Current swatch.
  final Color color;

  /// Receives submitted colors.
  final ValueChanged<Color> onChanged;

  /// Creates a six-digit RGB field.
  const _HexField({required this.label, required this.color, required this.onChanged});

  @override
  Widget build(BuildContext context) => _CommitField(
    text: color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase(),
    decoration: InputDecoration(labelText: label, prefixText: '#', isDense: true, border: const OutlineInputBorder()),
    validator: (text) => _parse(text ?? '') == null ? 'RRGGBB' : null,
    onCommit: (text) {
      final int? rgb = _parse(text);
      if (rgb == null) {
        return false;
      }
      onChanged(Color((color.toARGB32() & 0xff000000) | rgb));
      return true;
    },
  );

  /// Accepts plain six-digit RGB with an optional hash.
  static int? _parse(String text) {
    final String rgb = text.trim().replaceFirst(RegExp('^#'), '');
    return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(rgb) ? int.parse(rgb, radix: 16) : null;
  }
}

/// A named percent control with a readable value and arrow-key stepping.
class _Amount extends StatelessWidget {
  /// Caption of this control.
  final String label;

  /// Current fraction.
  final double value;

  /// Lowest valid fraction.
  final double min;

  /// Highest valid fraction.
  final double max;

  /// Receives live edits.
  final ValueChanged<double> onChanged;

  /// Closes continuous edits.
  final VoidCallback? onEnd;

  /// Creates one bounded slider.
  const _Amount({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onEnd,
    this.min = 0,
    this.max = 1,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(child: Text(label, overflow: .ellipsis)),
      Expanded(
        flex: 2,
        child: Semantics(
          label: label,
          child: Slider(value: value, min: min, max: max, onChanged: onChanged, onChangeEnd: (_) => onEnd?.call()),
        ),
      ),
      Text('${(value * 100).round()}%'),
    ],
  );
}

/// Draws a checkerboard, a sampled strip and circular stop handles.
class _RampPainter extends CustomPainter {
  /// Height of the sampled strip above the handles.
  static const double _stripHeight = 50;

  /// Vertical centre of the stop handles.
  static const double _handleCentre = 61;

  /// Interpolation model.
  final ColorGradient ramp;

  /// Currently selected stop.
  final int selected;

  /// Selection ring.
  final Color accent;

  /// Captures the ramp, selection and focus ink.
  _RampPainter(this.ramp, this.selected, this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    final Paint ink = Paint()..isAntiAlias = false;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, _stripHeight), const Radius.circular(8)));
    canvas.drawColor(const Color(0xfffafafa), BlendMode.srcOver);
    ink.color = const Color(0xffc7cbd4);
    for (int y = 0; y < _stripHeight; y += 8) {
      for (int x = y % 16; x < size.width; x += 16) {
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 8, 8), ink);
      }
    }
    final int columns = size.width.ceil().clamp(1, 2048);
    for (int column = 0; column < columns; column++) {
      ink.color = Color(ramp.sample(column / (columns == 1 ? 1 : columns - 1)));
      canvas.drawRect(Rect.fromLTRB(column * size.width / columns, 0, (column + 1) * size.width / columns, _stripHeight), ink);
    }
    canvas.restore();
    ink.isAntiAlias = true;
    for (final int index in [
      for (int other = 0; other < ramp.stops.length; other++)
        if (other != selected) other,
      selected,
    ]) {
      final GradientStop stop = ramp.stops[index];
      final Offset center = Offset(size.width * stop.position, _handleCentre);
      ink.color = index == selected ? accent : const Color(0xff444954);
      canvas.drawCircle(center, index == selected ? 11 : 9, ink);
      ink.color = const Color(0xffffffff);
      canvas.drawCircle(center, 8, ink);
      ink.color = Color(stop.color);
      canvas.drawCircle(center, 6, ink);
    }
  }

  @override
  bool shouldRepaint(_RampPainter old) => ramp != old.ramp || selected != old.selected || accent != old.accent;
}
