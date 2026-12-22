import 'dart:io';

Future<void> releaseTemporaryPhoto(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // The platform may already have cleared the temporary image.
  }
}
