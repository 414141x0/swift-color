# ``ColorKit``

Colour, from the light that an eye sees to the numbers that a file holds.

## Overview

Begin with a ``ColorValue``: three numbers, and the ``ColorSpace`` that says what they mean.

```swift
let brand = ColorValue(css: "oklch(70% 0.15 30)")!
let onScreen = brand.fitted(to: .sRGB)
```

For many colours, make a ``ColorTransform`` once and hand it whole pictures, or eight colours at a time as a ``ColorBatch``.

### Which space to use

- To choose colours: ``ColorSpace/oklch``. Lightness, chroma and hue mean what they say.
- To mix colours: ``ColorSpace/oklab``, or ``ColorValue/stirred(with:by:)`` for paint.
- To add light, blur or scale pictures: the `linear` form of the space the picture is in.
- For numbers that are measured or compared: ``ColorSpace/xyz`` and ``ColorSpace/lab``.

## Topics

### Colours

- ``ColorValue``
- ``ColorScale``
- ``ColorDifference``

### Spaces

- ``ColorSpace``
- ``ColorCurve``
- ``ColorMatrix``

### Pictures

- ``ColorTransform``
- ``ColorBatch``
- ``GamutMapping``
- ``GamutMapper``
- ``ToneMapping``
- ``ColorTable``

### Eyes and light

- ``CAM16``
- ``ColorVision``
- ``Whiteness``
- ``Spectrum``
- ``Pigment``
