import 'dart:js_interop';
import 'dart:js_interop_unsafe';

typedef VoidCallbackFn = void Function();

VoidCallbackFn registerOnlineListener(void Function() onOnline) {
  try {
    final JSFunction jsHandler = (() => onOnline()).toJS;
    globalContext.callMethod('addEventListener'.toJS, 'online'.toJS, jsHandler);
    return () {
      try {
        globalContext.callMethod(
          'removeEventListener'.toJS,
          'online'.toJS,
          jsHandler,
        );
      } catch (_) {}
    };
  } catch (_) {
    return () {};
  }
}

Future<void> requestWebNotificationPermission() async {
  try {
    if (!globalContext.has('Notification')) return;
    final ctor = globalContext.getProperty<JSObject?>('Notification'.toJS);
    if (ctor == null) return;
    final perm = ctor.getProperty<JSString?>('permission'.toJS)?.toDart;
    if (perm == 'default') {
      final promise = ctor.callMethod<JSPromise<JSAny?>?>(
        'requestPermission'.toJS,
      );
      if (promise != null) {
        await promise.toDart;
      }
    }
  } catch (_) {}
}

JSObject? _sharedAudioCtx;

void _playWebChime() {
  try {
    if (_sharedAudioCtx == null) {
      final audioCtor =
          globalContext.getProperty<JSFunction?>('AudioContext'.toJS) ??
              globalContext.getProperty<JSFunction?>('webkitAudioContext'.toJS);
      if (audioCtor == null) return;
      _sharedAudioCtx = audioCtor.callAsConstructor<JSObject>();
    }

    final ctx = _sharedAudioCtx!;
    final state = ctx.getProperty<JSString?>('state'.toJS)?.toDart;
    if (state == 'suspended') {
      ctx.callMethod('resume'.toJS);
    }
    final now = ctx.getProperty<JSNumber>('currentTime'.toJS).toDartDouble;
    final destination = ctx.getProperty<JSObject>('destination'.toJS);

    void scheduleTone(double freq, double startOffset, double duration) {
      final osc = ctx.callMethod<JSObject>('createOscillator'.toJS);
      final gain = ctx.callMethod<JSObject>('createGain'.toJS);
      osc.setProperty('type'.toJS, 'sine'.toJS);
      final freqParam = osc.getProperty<JSObject>('frequency'.toJS);
      freqParam.callMethod('setValueAtTime'.toJS, freq.toJS, (now + startOffset).toJS);

      final gainParam = gain.getProperty<JSObject>('gain'.toJS);
      gainParam.callMethod(
        'setValueAtTime'.toJS,
        0.001.toJS,
        (now + startOffset).toJS,
      );
      gainParam.callMethod(
        'exponentialRampToValueAtTime'.toJS,
        0.18.toJS,
        (now + startOffset + 0.02).toJS,
      );
      gainParam.callMethod(
        'exponentialRampToValueAtTime'.toJS,
        0.001.toJS,
        (now + startOffset + duration).toJS,
      );

      osc.callMethod('connect'.toJS, gain);
      gain.callMethod('connect'.toJS, destination);
      osc.callMethod('start'.toJS, (now + startOffset).toJS);
      osc.callMethod('stop'.toJS, (now + startOffset + duration).toJS);
    }

    scheduleTone(880.0, 0.0, 0.16);
    scheduleTone(1174.66, 0.14, 0.24);
  } catch (_) {}
}

void showWebNotification(String title, String body) {
  _playWebChime();
  try {
    if (!globalContext.has('Notification')) return;
    final ctor = globalContext.getProperty<JSFunction?>('Notification'.toJS);
    if (ctor == null) return;
    final perm = ctor.getProperty<JSString?>('permission'.toJS)?.toDart;
    if (perm != 'granted') return;

    final options = JSObject();
    options.setProperty('body'.toJS, body.toJS);
    options.setProperty('tag'.toJS, 'daily-tasks-reminder'.toJS);
    ctor.callAsConstructor<JSObject>(title.toJS, options);
  } catch (_) {}
}
