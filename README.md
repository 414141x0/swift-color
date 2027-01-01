# swift-color

Colour, from the light that an eye sees to the numbers that a file holds. Plain, memory-safe Swift that also compiles as Embedded Swift, for one colour or for all pixels of a film.

```swift
import ColorKit

let brand = ColorValue(css: "oklch(70% 0.15 30)")!
brand.contrast(with: .white)                                       // what can be read on what
brand.mixed(with: .white, by: 0.4)                                 // evenly, without a grey middle
brand.shades(withContrasts: [1.1, 1.5, 3, 4.5, 7, 12], to: .white) // a scale whose contrasts are known beforehand
brand.converted(to: .displayP3).css                                // "color(display-p3 …)"

// A picture, eight pixels at a time.
ColorTransform(from: .arriWideGamut3, to: .rec709).convert(&pixels)
```

## What is in it

| | |
|---|---|
| **Spaces** | sRGB, Display P3, DCI-P3, Rec. 601, 709 and 2020, PQ and HLG, Adobe RGB, ProPhoto, ACES, ACEScg and ACEScct; OKLab and OKLCh, CIELAB, CIELUV, XYZ, xyY, ICtCp, Jzazbz; HSL, HSV, HWB, YCbCr; and any three lights with `ColorSpace.rgb(red:green:blue:white:curve:)` |
| **Cameras** | ARRI LogC3 and LogC4, Sony S-Log2 and S-Log3, Canon Log 2 and 3, Panasonic V-Log, Nikon N-Log, Fujifilm F-Log and F-Log2, RED Log3G10, Blackmagic Film, DaVinci Intermediate, DJI D-Log, Leica L-Log, Apple Log, with their lights |
| **Seeing** | Differences (CIE 76, 94 and 2000, CMC, HyAB, OK, ITP), contrast, CIECAM16, eyes that see fewer colours, white points and how eyes get used to them |
| **Fitting** | Colours that a screen can't show, by hue as CSS does it; light that is too bright for it: Reinhard, filmic, ACES, AgX, Khronos Neutral, BT.2390 |
| **Mixing** | In any space and either way round, as light does it, or as paint does: `stirred(with:by:)` makes green of blue and yellow |
| **Light** | The colour of what glows and of daylight, the temperature of a white, spectra in eight bands |
| **More** | CSS colours read and written, scales for charts, `.cube` tables |

`ColorKitGPU` converts whole pictures on the GPU, by [swift-gpu](https://github.com/414141x0/swift-gpu): a `ColorConverter` from any space to any other, and a `FixedColorConverter` from one to one. A picture of 3840 × 2160 pixels takes an M4 Pro 0.7 ms and 0.4 ms, with the trip to the GPU and back. The second is as fast as copying it. In shaders of your own, written with [swift-shaders](https://github.com/414141x0/swift-shaders), `transform.converted(color)` does the same: only the steps that this transform has become a part of the shader, with no branches. If the transform changes while the program runs, give it to the shader as `ColorSteps`.

## How it works

Every space is made of the same few steps: unfold a hue, mix three numbers with a matrix, take each through a curve, mix again. `ColorTransform` joins the steps of two spaces into one matrix, and leaves out what cancels. So there is one piece of code for all pairs of spaces, for one colour, for eight at once and for the GPU, and a single colour comes out the same to the last bit as it does in a picture.

Nothing is cut off on the way. A colour outside of what a space can show has numbers below 0 or above 1, until `GamutMapping` or `clamped()` changes that.

Light of 1 is white as paper is. For PQ, that is 203 candelas for each square metre.

## How fast

Millions of pixels a second with four `Float` each, on one core of an M4 Pro: sRGB to XYZ 202, to OKLab 127, to CIELAB 121, to Display P3 105; OKLab to sRGB 184.

With a byte for each number: sRGB to Display P3 159, sRGB to linear 509, sRGB to OKLab 202.

## How right

`swift test` compares each space and each kind of difference with numbers from a library that computes with twice as many digits (most are the same to five digits or more), CIEDE2000 with its published hard cases, camera curves with what their makers print for middle grey, and the GPU with the processor.

`Tools/audit.sh` compiles all of it as Embedded Swift with strict memory safety, and checks that nothing is unsafe.

## Add it

```swift
.package(url: "https://github.com/414141x0/swift-color.git", .upToNextMinor(from: "0.3.0"))
```

and `.product(name: "ColorKit", package: "swift-color")` to the target. Needs Swift 6.4.

## Licence

MIT, see [LICENSE](LICENSE).
