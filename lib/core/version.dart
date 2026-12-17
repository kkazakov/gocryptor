/// App version shown in Settings and compared against GitHub releases.
///
/// Defaults to the release version; `--dart-define=GOCRYPTOR_VERSION=...` is used
/// only by verification builds to exercise the update dialog.
const String kGocryptorVersion =
    String.fromEnvironment('GOCRYPTOR_VERSION', defaultValue: '0.6.0');
