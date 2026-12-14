import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'cancel_token.dart';

Future<List<PlatformFile>> pickResourceFiles(
        List<String> extensions, bool multiple) =>
    throw UnsupportedError('仅限浏览器');

Future<String?> sendResourceFiles(
        Uri uri,
        Map<String, String> headers,
        Map<String, String> fields,
        List<PlatformFile> files,
        List<PlatformFile> answers,
        CancelToken? cancellation,
        void Function(int, int, int, int)? progress) =>
    throw UnsupportedError('仅限浏览器');

Future<Uint8List?> pickCoursePhoto() => throw UnsupportedError('仅限浏览器');
