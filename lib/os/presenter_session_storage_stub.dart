// Non-web: presentation state lives only for the app process.
final _presenterSession = <String, String>{};

String? readPresenterSession(String key) => _presenterSession[key];

void writePresenterSession(String key, String? value) {
  if (value == null) {
    _presenterSession.remove(key);
  } else {
    _presenterSession[key] = value;
  }
}
