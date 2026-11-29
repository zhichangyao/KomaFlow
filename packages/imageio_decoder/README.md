# imageio_decoder

Local Flutter plugin of KomaFlow: decodes images with Apple's ImageIO on
macOS and iOS from one shared Swift source (`sharedDarwinSource: true`).

- Decodes at a target size (ImageIO downsamples while decoding), applies EXIF
  orientation, converts to sRGB, returns a `ui.Image`.
- Supports everything the OS can read, including HEIC, AVIF (macOS 13 /
  iOS 16) and JPEG XL (macOS 14 / iOS 17). `supportedExtensions()` reports
  what the current device can decode.
- Decoding runs on a background dispatch queue, never on the platform thread.

```dart
final img = await ImageioDecoder.decode(bytes: data, maxWidth: 1600, maxHeight: 1200);
// img.image is a ui.Image; img.sourceWidth / sourceHeight are the original size.
```

MIT License, see `LICENSE`.
