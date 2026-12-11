/// No audio hardware or browser dependency in widget tests and native builds.
class ActivityAudio {
  bool get available => false;
  void setEnabled(bool enabled) {}
  void countdown() {}
  void go() {}
  void tick() {}
  void finish() {}
  void dispose() {}
}
