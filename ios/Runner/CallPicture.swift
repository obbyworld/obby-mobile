import AVFoundation
import WebRTC

/// Draws what somebody in a call sends. The view of WebRTC draws with Metal, which stops while the
/// app is in the background.
final class CallPicture: UIView, RTCVideoRenderer {
  private let picture = AVSampleBufferDisplayLayer()
  private var rotation = RTCVideoRotation._0

  var track: RTCVideoTrack? {
    didSet {
      guard track !== oldValue else { return }
      oldValue?.remove(self)
      picture.flushAndRemoveImage()
      track?.add(self)
    }
  }

  init() {
    super.init(frame: .zero)
    backgroundColor = .black
    clipsToBounds = true
    picture.videoGravity = .resizeAspect
    layer.addSublayer(picture)
  }

  required init?(coder: NSCoder) { nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    let isTurned = rotation == ._90 || rotation == ._270
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    picture.setAffineTransform(.identity)
    picture.bounds.size =
      isTurned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
    picture.position = CGPoint(x: bounds.midX, y: bounds.midY)
    picture.setAffineTransform(
      CGAffineTransform(rotationAngle: .pi / 180 * CGFloat(rotation.rawValue)))
    CATransaction.commit()
  }

  func setSize(_ size: CGSize) {}

  func renderFrame(_ frame: RTCVideoFrame?) {
    guard let frame, let sample = sampleOf(frame) else { return }
    let rotation = frame.rotation
    DispatchQueue.main.async {
      if rotation != self.rotation {
        self.rotation = rotation
        self.setNeedsLayout()
      }
      if self.picture.status == .failed { self.picture.flush() }
      self.picture.enqueue(sample)
    }
  }

  private func sampleOf(_ frame: RTCVideoFrame) -> CMSampleBuffer? {
    guard let pixels = (frame.buffer as? RTCCVPixelBuffer)?.pixelBuffer ?? copyOf(frame) else {
      return nil
    }
    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(
      allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
    guard let format else { return nil }
    var timing = CMSampleTimingInfo(
      duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
      decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
      allocator: nil, imageBuffer: pixels, formatDescription: format, sampleTiming: &timing,
      sampleBufferOut: &sample)
    return sample
  }

  private func copyOf(_ frame: RTCVideoFrame) -> CVPixelBuffer? {
    let source = frame.buffer.toI420()
    var made: CVPixelBuffer?
    CVPixelBufferCreate(
      nil, Int(source.width), Int(source.height), kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
      [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
    guard let made else { return nil }
    CVPixelBufferLockBaseAddress(made, [])
    defer { CVPixelBufferUnlockBaseAddress(made, []) }
    guard let y = CVPixelBufferGetBaseAddressOfPlane(made, 0),
      let uv = CVPixelBufferGetBaseAddressOfPlane(made, 1)
    else { return nil }
    RTCYUVHelper.i420(
      toNV12: source.dataY, srcStrideY: source.strideY, srcU: source.dataU,
      srcStrideU: source.strideU, srcV: source.dataV, srcStrideV: source.strideV,
      dstY: y.assumingMemoryBound(to: UInt8.self),
      dstStrideY: Int32(CVPixelBufferGetBytesPerRowOfPlane(made, 0)),
      dstUV: uv.assumingMemoryBound(to: UInt8.self),
      dstStrideUV: Int32(CVPixelBufferGetBytesPerRowOfPlane(made, 1)), width: source.width,
      height: source.height)
    return made
  }
}
