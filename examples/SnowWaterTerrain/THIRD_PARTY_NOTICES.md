# Third-party shader notices

These notices cover the identified shader helpers. Other sources and methods are listed in [credit.md](credit.md).

## David Hoskins — Hash without Sine

Variants of this hash appear in the sculpt and material common layers, all fur, fibre, leaf and terrain studies, and 70 of the study-union shaders. Those 70 are mechanical 11, construction 01–09, textiles 05–14, wear 10–16, liquids 01–15, ice 01–11, plants 01–15 and animal 01–02. The [per-file credits](credit.md) identify each use. [Original shader](https://www.shadertoy.com/view/4djSRW) · [Published copy with notice](https://github.com/dartmouth-vcl/sparse-conv-gpis-shadertoy/blob/master/hash.glsl)

```text
Copyright (c)2014 David Hoskins.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Stephen Hill — ACES fitted transform

All 30 terrain shaders use Hill’s fit, including its input and output matrices. Baking Lab credits Hill for the implementation and distributes it under the following license. [ACES.hlsl](https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl) · [Baking Lab license](https://github.com/TheRealMJP/BakingLab/blob/master/LICENSE)

```text
MIT License

Copyright (c) 2016 MJP

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Krzysztof Narkowicz — ACES Filmic Tone Mapping Curve

The ten fibre studies, ten leaf studies, fur studies 01–09 and mechanical studies 01–10 use Narkowicz’s five-coefficient fit. The author offers the implementation under CC0 or MIT. [Author’s publication and terms](https://knarkowicz.wordpress.com/2016/01/06/aces-filmic-tone-mapping-curve/)

## Inigo Quilez — box and capped-cylinder distance functions

The sculpt and material common layers use the box and capped-cylinder formulas credited to Quilez. Sculpt tools 21, 22 and 25 use this distance construction in their rounded corner, cutter and pocket sections. Microsoft’s DirectX sample preserves the following upstream notice alongside the matching functions. Other shaders using a matching mathematical distance construction appear in the [formula credits](credit.md#distance-formulas). [Source and notice](https://github.com/microsoft/DirectX-Graphics-Samples/blob/35f6060f2e1884c9807a965a265fa5c6b0326995/Samples/Desktop/D3D12Raytracing/src/D3D12RaytracingProceduralGeometry/SignedDistancePrimitives.hlsli)

```text
MIT License
Copyright(c) 2013 Inigo Quilez

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files(the Software), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is furnished
to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS
OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR
IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

## Austin Appleby — MurmurHash3 finalizer

The following studies adapt the integer-mixing rounds from Austin Appleby’s `fmix32` for their procedural variation. Appleby placed MurmurHash3 in the public domain. [Upstream source and dedication](https://github.com/aappleby/smhasher/blob/master/src/MurmurHash3.cpp)

[Fish scales](credit.md#shader-animal-lib-13-fish-scales) · [Agate slice with bands growing inward from a cavity](credit.md#shader-minerals-lib-01-agate-slice-with-bands-growing-inward-from-a-cavity) · [Quartz points lining a geode](credit.md#shader-minerals-lib-02-quartz-points-lining-a-geode) · [Splitting mica sheets](credit.md#shader-minerals-lib-03-splitting-mica-sheets) · [Intergrown pyrite cubes](credit.md#shader-minerals-lib-04-intergrown-pyrite-cubes) · [Porous travertine](credit.md#shader-minerals-lib-05-porous-travertine) · [Interlocking granite grains](credit.md#shader-minerals-lib-06-interlocking-granite-grains) · [Garnet crystals embedded in schist](credit.md#shader-minerals-lib-07-garnet-crystals-embedded-in-schist) · [Fossil fragments in a limestone cut](credit.md#shader-minerals-lib-08-fossil-fragments-in-a-limestone-cut) · [Crossed metal bands in an etched meteorite](credit.md#shader-minerals-lib-09-crossed-metal-bands-in-an-etched-meteorite)
