typedef VoidCallbackFn = void Function();

VoidCallbackFn registerOnlineListener(void Function() onOnline) {
  return () {};
}

Future<void> requestWebNotificationPermission() async {}

void showWebNotification(String title, String body) {}
