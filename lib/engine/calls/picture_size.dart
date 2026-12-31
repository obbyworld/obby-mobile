/// What we ask of the encoder for the one picture we send. The scale
/// divides the size of the camera.
typedef PictureSize = ({double scale, int bitsPerSecond, int framesPerSecond});

/// The server passes on every picture as it is, so all of us make ours smaller
/// as more people send one.
PictureSize pictureSizeFor(int senders, {bool isScreen = false}) =>
    switch (senders) {
      _ when isScreen => (
        scale: 1,
        bitsPerSecond: 1500000,
        framesPerSecond: 10,
      ),
      <= 1 => (scale: 1, bitsPerSecond: 1500000, framesPerSecond: 30),
      2 => (scale: 1.5, bitsPerSecond: 800000, framesPerSecond: 30),
      <= 4 => (scale: 2, bitsPerSecond: 450000, framesPerSecond: 24),
      <= 9 => (scale: 3, bitsPerSecond: 200000, framesPerSecond: 15),
      _ => (scale: 4, bitsPerSecond: 120000, framesPerSecond: 15),
    };
