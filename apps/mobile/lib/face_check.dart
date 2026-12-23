/// Whether the server wants a selfie at sign-in, check-in and check-out.
///
/// The server decides (FACE_CHECK_ENABLED in its .env file) and says so at
/// sign-in and whenever the profile is loaded, so switching the face check on
/// or off needs no new app. It stays on until the server says it is off.
abstract final class FaceCheck {
  static bool required = true;

  /// Reads the answer from a sign-in or profile response.
  static void read(Map<dynamic, dynamic> json) =>
      required = json['face_check_required'] != false;
}
