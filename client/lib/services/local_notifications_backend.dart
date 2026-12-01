import 'dart:async';
import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/task_reminders.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Task reminders as the system's local notifications (FR-3.22).
///
/// - Android, iOS and macOS: scheduled with the system, so they appear with
///   the app closed. Android needs the notification permission (13+) and, for
///   the exact time, the exact-alarm permission; without it the time may drift
///   by minutes.
/// - Linux and Windows: the plugin cannot schedule, so the app keeps one timer
///   per reminder and shows the notification itself: **only while it runs**.
///
/// Not tested on a device: the package and the native configuration follow its
/// documentation.
class LocalNotificationsBackend implements ReminderBackend {
  LocalNotificationsBackend({required Locale Function() locale})
    : _locale = locale;

  final Locale Function() _locale;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final Map<int, Timer> _timers = {};
  bool _zoneReady = false;

  static const _channelId = 'task_reminders';

  bool get _scheduledBySystem =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  @override
  Future<void> init(void Function(String noteId) onTap) async {
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      _zoneReady = true;
    } catch (e) {
      // Without the zone a time cannot be scheduled for the right moment.
      debugPrint('Could not read the time zone: $e');
    }

    // No permission is asked here: it is asked when a reminder exists.
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: darwin,
        macOS: darwin,
        linux: LinuxInitializationSettings(defaultActionName: 'Open'),
        windows: WindowsInitializationSettings(
          appName: 'Cephal',
          appUserModelId: 'app.cephal.Cephal',
          guid: 'c5b2a2e4-8f3d-4a64-9d33-6f1d4f9d7a10',
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) onTap(payload);
      },
    );
  }

  @override
  Future<String?> launchNoteId() async {
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    final payload = launch.notificationResponse?.payload;
    return payload == null || payload.isEmpty ? null : payload;
  }

  @override
  Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      final android =
          _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      final granted = await android?.requestNotificationsPermission() ?? true;
      // The exact time needs its own permission; asked once, and a refusal
      // only makes the notification late by minutes.
      if (granted && await android?.canScheduleExactNotifications() == false) {
        await android?.requestExactAlarmsPermission();
      }
      return granted;
    }
    if (Platform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true) ??
          false;
    }
    if (Platform.isMacOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true) ??
          false;
    }
    return true;
  }

  NotificationDetails _details() {
    final l10n = lookupAppLocalizations(_locale());
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        l10n.remindersChannelName,
        channelDescription: l10n.remindersChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: const DarwinNotificationDetails(),
      macOS: const DarwinNotificationDetails(),
      linux: const LinuxNotificationDetails(),
      windows: const WindowsNotificationDetails(),
    );
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();

    if (_scheduledBySystem) {
      await _plugin.cancelAllPendingNotifications();
      if (!_zoneReady) return;
      final android =
          Platform.isAndroid
              ? _plugin
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
              : null;
      final exact = await android?.canScheduleExactNotifications() ?? true;
      for (final r in reminders) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          scheduledDate: tz.TZDateTime.from(r.at, tz.local),
          notificationDetails: _details(),
          androidScheduleMode:
              exact
                  ? AndroidScheduleMode.exactAllowWhileIdle
                  : AndroidScheduleMode.inexactAllowWhileIdle,
          payload: r.noteId,
        );
      }
      return;
    }

    // Linux and Windows: a timer per reminder, while the app is running.
    final now = DateTime.now();
    for (final r in reminders) {
      final wait = r.at.difference(now);
      if (wait.isNegative) continue;
      _timers[r.id] = Timer(wait, () {
        _timers.remove(r.id);
        _plugin.show(
          id: r.id,
          title: r.title,
          body: r.body,
          notificationDetails: _details(),
          payload: r.noteId,
        );
      });
    }
  }
}
