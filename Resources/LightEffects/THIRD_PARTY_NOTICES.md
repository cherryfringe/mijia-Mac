# Third-party light effects

The light previews use adapted source code from these GitHub projects. The
device-control code and the surrounding SwiftUI UI remain part of MijiaLocal.

## Desk lamp light cone

- Source: https://github.com/Kellsonphilips/CSS-HTML-Lamp-Animation
- License: MIT
- Copyright: © 2022 Orji Philip
- Adaptation: the light-cone geometry is hosted in a transparent local
  WebKit view and receives brightness/color state from the SwiftUI host.

## Smart bulb product preview

- Asset: `Resources/mijia-smart-bulb-transparent.png`, bundled for the local
  product preview.
- Adaptation: the transparent product image is hosted in a local WebKit view;
  brightness controls emission and color temperature controls the light halo.

## MIT License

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
