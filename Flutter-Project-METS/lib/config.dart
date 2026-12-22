/// Address of the backend server, e.g. "https://test-api.example.com/v1".
///
/// Empty (the default) = the app uses its sample data and needs no server.
/// To use a server, start the app with:
///
///   flutter run --dart-define=API_BASE_URL=https://test-api.example.com/v1
///
/// The address is built into the app, so nothing needs to change in the code.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
