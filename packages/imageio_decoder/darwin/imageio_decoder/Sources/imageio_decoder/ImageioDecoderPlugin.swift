// Decodes images with Apple's ImageIO on macOS and iOS (one shared source,
// `sharedDarwinSource: true`). Used by the reader for formats Flutter cannot
// decode (HEIC, AVIF, JPEG XL, TIFF) and wherever ImageIO is faster.
//
// Decoding is done at the requested display size: ImageIO's thumbnail API
// downsamples while decoding (e.g. JPEG DCT scaling), applies the EXIF
// orientation, and the result is converted to sRGB RGBA8 premultiplied,
// the layout Flutter's `ImageDescriptor.raw` / `rgba8888` expects.

#if os(iOS)
  import Flutter
  import UIKit
#elseif os(macOS)
  import Cocoa
  import FlutterMacOS
#endif
import ImageIO
import UniformTypeIdentifiers

public class ImageioDecoderPlugin: NSObject, FlutterPlugin {
  /// Longest side we ever produce; larger textures fail on some GPUs.
  private static let maxTextureSide = 16384

  /// Decoding runs here, never on the platform (main) thread.
  private let queue = DispatchQueue(
    label: "imageio_decoder.decode", qos: .userInitiated, attributes: .concurrent)

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "imageio_decoder", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(ImageioDecoderPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "supportedExtensions":
      result(Self.supportedExtensions())
    case "decode":
      guard let args = call.arguments as? [String: Any],
        let maxWidth = args["maxWidth"] as? Int, maxWidth > 0
      else {
        result(FlutterError(code: "bad_args", message: "maxWidth is required", details: nil))
        return
      }
      let maxHeight = args["maxHeight"] as? Int
      let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data
      let path = args["path"] as? String
      queue.async {
        let reply: Any = autoreleasepool {
          do {
            return try Self.decode(
              bytes: bytes, path: path, maxWidth: maxWidth, maxHeight: maxHeight)
          } catch let error as DecodeError {
            return FlutterError(code: "decode_failed", message: error.message, details: nil)
          } catch {
            return FlutterError(code: "decode_failed", message: "\(error)", details: nil)
          }
        }
        // FlutterResult must be called on the platform thread.
        DispatchQueue.main.async { result(reply) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  struct DecodeError: Error {
    let message: String
  }

  /// File extensions (lowercase, no dot) this OS version can decode.
  static func supportedExtensions() -> [String] {
    let identifiers = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
    var extensions = Set<String>()
    for identifier in identifiers {
      guard let type = UTType(identifier) else { continue }
      for ext in type.tags[.filenameExtension] ?? [] {
        extensions.insert(ext.lowercased())
      }
    }
    return extensions.sorted()
  }

  static func decode(bytes: Data?, path: String?, maxWidth: Int, maxHeight: Int?) throws
    -> [String: Any]
  {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    let source: CGImageSource?
    if let bytes = bytes {
      source = CGImageSourceCreateWithData(bytes as CFData, options)
    } else if let path = path {
      source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, options)
    } else {
      throw DecodeError(message: "neither bytes nor path given")
    }
    guard let source = source, CGImageSourceGetCount(source) > 0 else {
      throw DecodeError(message: "not an image ImageIO can read")
    }

    // Size as displayed (orientations 5-8 rotate by 90 degrees).
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    guard var width = properties[kCGImagePropertyPixelWidth] as? Int,
      var height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0
    else {
      throw DecodeError(message: "image has no size")
    }
    let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
    if (5...8).contains(orientation) { swap(&width, &height) }

    // Fit into the target box, never upscale, cap the texture size.
    var scale = Double(maxWidth) / Double(width)
    if let maxHeight = maxHeight, maxHeight > 0 {
      scale = min(scale, Double(maxHeight) / Double(height))
    }
    scale = min(scale, 1.0, Double(maxTextureSide) / Double(max(width, height)))

    let targetWidth = max(1, Int((Double(width) * scale).rounded()))
    let targetHeight = max(1, Int((Double(height) * scale).rounded()))

    let decodeStart = CFAbsoluteTimeGetCurrent()
    let image: CGImage
    // Fast path for JPEG at least twice the target size: DCT scaling skips
    // detail while decoding (factor 2, 4 or 8), then the draw below scales
    // precisely. Measured: ~2x faster than Flutter's decoder for large JPEGs.
    // Other formats ignore the factor (full-size decode + costly scaling), so
    // they use the thumbnail path. Only unrotated images: CreateImageAtIndex
    // does not apply the EXIF orientation.
    let isJPEG = (CGImageSourceGetType(source) as String?) == UTType.jpeg.identifier
    let factor = [8, 4, 2].first { width / $0 >= targetWidth && height / $0 >= targetHeight } ?? 1
    if isJPEG, factor > 1, orientation == 1,
      let subsampled = CGImageSourceCreateImageAtIndex(
        source, 0,
        [
          kCGImageSourceSubsampleFactor: factor,
          kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    {
      image = subsampled
    } else {
      // General path: the thumbnail API applies the EXIF orientation.
      let thumbnailOptions =
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(targetWidth, targetHeight),
          kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
      guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions)
      else {
        throw DecodeError(message: "decoding failed")
      }
      image = thumbnail
    }
    let drawStart = CFAbsoluteTimeGetCurrent()

    // Draw into sRGB RGBA8 premultiplied (byte order R, G, B, A).
    // The thumbnail is already at target size; a subsampled image is scaled
    // down to it here (never up).
    let w = min(targetWidth, image.width)
    let h = min(targetHeight, image.height)
    let bytesPerRow = w * 4
    var pixels = Data(count: bytesPerRow * h)
    let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
          bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.byteOrder32Big.rawValue)
      else { return false }
      // At most a 2x reduction remains after subsampling; medium is enough
      // and much cheaper than high. (Thumbnails are already at size.)
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard drawn else { throw DecodeError(message: "cannot create bitmap context") }
    let end = CFAbsoluteTimeGetCurrent()

    return [
      "width": w,
      "height": h,
      "sourceWidth": width,
      "sourceHeight": height,
      "pixels": FlutterStandardTypedData(bytes: pixels),
      // Native timings in milliseconds, for profiling.
      "decodeMs": (drawStart - decodeStart) * 1000,
      "drawMs": (end - drawStart) * 1000,
    ]
  }
}
