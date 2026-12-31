import Flutter
import ImageIO
import UniformTypeIdentifiers

/// Draws pictures again, upright and in a format that every app opens.
enum Pictures {
  private static let longestSide = 6000
  private static let quality = 0.92

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(
      name: "world.obby.mobile/pictures", binaryMessenger: messenger,
      codec: FlutterStandardMethodCodec.sharedInstance(),
      taskQueue: messenger.makeBackgroundTaskQueue?()
    ).setMethodCallHandler { call, result in
      guard call.method == "redraw", let path = call.arguments as? String else {
        return result(FlutterMethodNotImplemented)
      }
      result(redraw(URL(fileURLWithPath: path)))
    }
  }

  private static func redraw(_ file: URL) -> Bool {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ]
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
      let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return false }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let hasAlpha = properties?[kCGImagePropertyHasAlpha] as? Bool ?? false
    let type = hasAlpha ? UTType.png : UTType.jpeg
    let data = NSMutableData()
    guard
      let target = CGImageDestinationCreateWithData(
        data, type.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(
      target, picture, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(target) && data.write(to: file, atomically: true)
  }
}
