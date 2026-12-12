# Using GradientPad

## Stop editing

Stops use packed 8-bit sRGB ARGB integers. Positions are normalized to 0 through 1. Tapping the strip samples a new color. Drag handles within their neighbors' positions. The selector reaches each individual stop, including coincident ones. Enter a six-digit RGB value to preserve the existing alpha, or provide a `colorBuilder` returning your own control. The color and position fields apply their text on Enter or when they lose focus; invalid text reverts.

The midpoint specifies where a segment reaches halfway. It is relative to that segment and limited to 5–95%. Reversal also mirrors midpoints. Endpoint positions remain fixed. A separate `GradientOpacityStop` list supplies an independent opacity function. A stop's authored alpha and rendered opacity can differ under the linear and perceptual response curves.

## Rendering

Use `sample` for packed colors and `sampleRgba` for straight floating components. At a hard edge use `fromLeft: true` for the incoming color. `sampleLocations` includes the discontinuities for custom renderers. Conversion of ICC profiles and document-specific process inks belongs to the host. A simple two-color Flutter linear gradient cannot reproduce every interpolation mode here.

Keep the most recent value in the host. `onChangeEnd` marks an undo boundary. Use `GradientLabels` to customize names and tooltips.

## Colour-managed ramps

For stops that also carry profile-specific components, implement `GradientKnot` on your stop and mix `GradientSampler` into your immutable ramp. Supply ordered stops at both endpoints. Keep exact opacity in `opacity`, even when `color` holds a rounded preview. Override `sampleRgba` for the additional components and call `super.sampleRgba` for packed colours. Cache one `GradientRgbStops` per resolved profile to reuse its linear and OKLab conversions.
