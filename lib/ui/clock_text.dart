/// A length or a place in a sound or a film.
String clockText(Duration time) {
  String two(int number) => '$number'.padLeft(2, '0');
  final minutes = time.inMinutes.remainder(60);
  final seconds = two(time.inSeconds.remainder(60));
  return time.inHours > 0
      ? '${time.inHours}:${two(minutes)}:$seconds'
      : '$minutes:$seconds';
}
