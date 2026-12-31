import 'package:file_picker/file_picker.dart';

/// Stands in for the file picker of the phone.
final class FakeFilePicker extends FilePickerPlatform {
  List<String> chosen = const [];

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [for (final path in chosen) _PathFile(path)];
}

final class _PathFile extends PlatformFile {
  new(this._path);

  final String _path;

  @override
  Uri get uri => Uri.file(_path);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
