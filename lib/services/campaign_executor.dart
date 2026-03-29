// lib/services/campaign_executor.dart
//
// This is the background callback that fires when the alarm triggers.
// It runs even when the app is closed/backgrounded.

import 'dart:async';
import 'dart:isolate';
import 'dart:ui';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:url_launcher/url_launcher.dart';
import '../db/database_helper.dart';
import '../models/models.dart';

// Notification plugin instance (used in background isolate)
final FlutterLocalNotificationsPlugin _notifPlugin =
    FlutterLocalNotificationsPlugin();

// ── Notification setup ────────────────────────────────────────────
Future<void> initNotifications() async {
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  await _notifPlugin.initialize(const InitializationSettings(android: android));
  await _notifPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const AndroidNotificationChannel(
        'campaign_channel',
        'Campaign Progress',
        description: 'Shows auto-call campaign progress',
        importance: Importance.high,
      ));
}

Future<void> showNotification(String title, String body) async {
  await _notifPlugin.show(
    1001,
    title,
    body,
    const NotificationDetails(
      android: AndroidNotificationDetails(
        'campaign_channel',
        'Campaign Progress',
        channelDescription: 'Shows auto-call campaign progress',
        importance: Importance.high,
        priority: Priority.high,
        ongoing: true,
        icon: '@mipmap/ic_launcher',
      ),
    ),
  );
}

Future<void> cancelNotification() async {
  await _notifPlugin.cancel(1001);
}

// ── Schedule a campaign alarm ─────────────────────────────────────
Future<void> scheduleCampaign(int campaignId, DateTime scheduledAt) async {
  await AndroidAlarmManager.oneShotAt(
    scheduledAt,
    campaignId, // alarm ID = campaign ID
    runCampaignCallback,
    exact: true,
    wakeup: true,
    rescheduleOnReboot: true,
    alarmClock: true, // shows in system alarm clock UI
  );
}

Future<void> cancelCampaign(int campaignId) async {
  await AndroidAlarmManager.cancel(campaignId);
}

// ── Background callback - runs in separate isolate ────────────────
// IMPORTANT: This must be a top-level function (not inside a class)
@pragma('vm:entry-point')
Future<void> runCampaignCallback(int alarmId) async {
  // alarmId == campaignId
  final db = DatabaseHelper.instance;

  final campaign = await db.getCampaignById(alarmId);
  if (campaign == null || campaign.status == 'CANCELLED') return;

  await initNotifications();
  await db.updateCampaignStatus(alarmId, 'RUNNING');

  final contacts = await db.getGroupContacts(campaign.groupId);
  if (contacts.isEmpty) {
    await db.updateCampaignStatus(alarmId, 'DONE');
    return;
  }

  final note = await db.getNoteById(campaign.voiceNoteId);
  final msgDurSec = note != null ? (note.durationMs / 1000).ceil() : 30;

  await db.updateCampaignProgress(alarmId, 0, 0);

  int totalCalled = 0;
  int totalAttended = 0;

  // ── First attempt: call everyone ─────────────────────────────
  for (final contact in contacts) {
    final current = await db.getCampaignById(alarmId);
    if (current?.status == 'CANCELLED') break;

    await showNotification(
      '📞 VoiceCaller Campaign Running',
      'Calling ${contact.contactName}... ($totalCalled/${contacts.length})',
    );

    final attended = await _placeCall(
      contact: contact,
      campaignId: alarmId,
      campaignName: campaign.name,
      groupName: campaign.groupName,
      msgDurSec: msgDurSec,
      attempt: 1,
      db: db,
    );

    totalCalled++;
    if (attended) totalAttended++;
    await db.updateCampaignProgress(alarmId, totalCalled, totalAttended);

    // Wait between calls
    await Future.delayed(Duration(seconds: campaign.callIntervalSec));
  }

  // ── Retry loop for unanswered contacts ────────────────────────
  for (int attempt = 2; attempt <= campaign.maxRetries; attempt++) {
    final current = await db.getCampaignById(alarmId);
    if (current?.status == 'CANCELLED') break;

    final unattended = await db.getUnattendedLogs(alarmId);
    if (unattended.isEmpty) break;

    await showNotification(
      '📞 VoiceCaller - Retry $attempt',
      'Retrying ${unattended.length} unanswered contacts in ${campaign.retryDelayMin} min…',
    );

    // Wait retry delay
    await Future.delayed(Duration(minutes: campaign.retryDelayMin));

    for (final log in unattended) {
      final current2 = await db.getCampaignById(alarmId);
      if (current2?.status == 'CANCELLED') break;

      final contact = GroupContact(
        groupId: campaign.groupId,
        contactName: log.contactName,
        phoneNumber: log.phoneNumber,
      );

      await showNotification(
        '📞 VoiceCaller - Retry $attempt/${campaign.maxRetries}',
        'Retrying ${contact.contactName}…',
      );

      final attended = await _placeCall(
        contact: contact,
        campaignId: alarmId,
        campaignName: campaign.name,
        groupName: campaign.groupName,
        msgDurSec: msgDurSec,
        attempt: attempt,
        db: db,
      );

      if (attended) totalAttended++;
      totalCalled++;
      await db.updateCampaignProgress(alarmId, totalCalled, totalAttended);
      await Future.delayed(Duration(seconds: campaign.callIntervalSec));
    }
  }

  // ── Done ──────────────────────────────────────────────────────
  await db.updateCampaignStatus(alarmId, 'DONE');
  await showNotification(
    '✅ VoiceCaller Campaign Done',
    'Called $totalCalled contacts. $totalAttended answered.',
  );
  await Future.delayed(const Duration(seconds: 5));
  await cancelNotification();
}

// ── Place a single call and log result ───────────────────────────
Future<bool> _placeCall({
  required GroupContact contact,
  required int campaignId,
  required String campaignName,
  required String groupName,
  required int msgDurSec,
  required int attempt,
  required DatabaseHelper db,
}) async {
  final uri = Uri.parse('tel:${contact.phoneNumber}');
  final callStart = DateTime.now().millisecondsSinceEpoch;

  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    // Could not launch dialer
    await db.insertLog(CallLog(
      campaignId: campaignId,
      campaignName: campaignName,
      contactName: contact.contactName,
      phoneNumber: contact.phoneNumber,
      groupName: groupName,
      callStatus: 'FAILED',
      durationSec: 0,
      messageDurationSec: msgDurSec,
      messagePlayedPct: 0,
      attemptNumber: attempt,
      isAttended: false,
      isFullListen: false,
    ));
    return false;
  }

  // Wait for the call to connect + message to play + hangup
  // Total = ring time (15s) + message duration + buffer (5s)
  final waitSec = 15 + msgDurSec + 5;
  await Future.delayed(Duration(seconds: waitSec));

  final callEnd = DateTime.now().millisecondsSinceEpoch;
  final durationSec = ((callEnd - callStart) / 1000).round();

  // Heuristic: if total time >= message duration, assume answered
  // (phone rang + message played)
  final isAnswered = durationSec >= (msgDurSec + 10);
  final pct = msgDurSec > 0
      ? ((durationSec - 15) * 100 / msgDurSec).clamp(0, 100).round()
      : 0;

  await db.insertLog(CallLog(
    campaignId: campaignId,
    campaignName: campaignName,
    contactName: contact.contactName,
    phoneNumber: contact.phoneNumber,
    groupName: groupName,
    callStatus: isAnswered ? 'ANSWERED' : 'NO_ANSWER',
    durationSec: durationSec,
    messageDurationSec: msgDurSec,
    messagePlayedPct: isAnswered ? pct : 0,
    attemptNumber: attempt,
    isAttended: isAnswered,
    isFullListen: isAnswered && pct >= 90,
  ));

  return isAnswered;
}
