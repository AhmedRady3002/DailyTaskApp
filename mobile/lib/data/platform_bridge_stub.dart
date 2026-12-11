typedef VoidCallbackFn = void Function();

VoidCallbackFn registerOnlineListener(void Function() onOnline) {
  return () {};
}

Future<void> requestWebNotificationPermission() async {}

String getWebNotificationPermission() => 'granted';

void unlockWebAudio() {}

void showWebNotification(String title, String body) {}
