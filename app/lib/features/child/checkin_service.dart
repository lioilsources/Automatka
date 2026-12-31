import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

enum CheckinResult { sent, queued, outsideGeofence, noLocation, rejected }

const _queueKey = 'checkin_queue';

/// Zpráva čekající na odeslání. Serializace je oddělená kvůli testům.
class PendingCheckin {
  final String eventId;
  final String placeId;
  final String kind;
  final DateTime clientTs;
  final double? lat;
  final double? lng;
  final bool unverifiable;

  PendingCheckin({
    required this.eventId,
    required this.placeId,
    required this.kind,
    required this.clientTs,
    this.lat,
    this.lng,
    this.unverifiable = false,
  });

  Map<String, dynamic> toRpcParams() => {
        'p_place_id': placeId,
        'p_kind': kind,
        'p_lat': lat,
        'p_lng': lng,
        'p_client_ts': clientTs.toUtc().toIso8601String(),
        'p_unverifiable': unverifiable,
        'p_client_event_id': eventId,
      };

  factory PendingCheckin.fromRpcParams(Map<String, dynamic> m) => PendingCheckin(
        eventId: m['p_client_event_id'] as String,
        placeId: m['p_place_id'] as String,
        kind: m['p_kind'] as String,
        clientTs: DateTime.parse(m['p_client_ts'] as String),
        lat: (m['p_lat'] as num?)?.toDouble(),
        lng: (m['p_lng'] as num?)?.toDouble(),
        unverifiable: m['p_unverifiable'] as bool? ?? false,
      );
}

/// Poloha se čte jen tady, až po stisku tlačítka (When In Use).
/// Do fronty jde jen dokud zařízení nemá signál; po odeslání se maže.
class CheckinService {
  static Future<CheckinResult> press({
    required String placeId,
    required String kind,
    bool unverifiable = false,
  }) async {
    final pressedAt = DateTime.now();
    Position? pos;
    if (!unverifiable) {
      pos = await _position();
      if (pos == null) return CheckinResult.noLocation;
    }
    final pending = PendingCheckin(
      eventId: const Uuid().v4(),
      placeId: placeId,
      kind: kind,
      clientTs: pressedAt,
      lat: pos?.latitude,
      lng: pos?.longitude,
      unverifiable: unverifiable,
    );

    final result = await _send(pending);
    if (result == null) {
      await _enqueue(pending);
      return CheckinResult.queued;
    }
    return result;
  }

  /// Odešle frontu. Volá se po startu a po návratu signálu.
  /// Vrací true, pokud se něco doručilo.
  static Future<bool> flush() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_queueKey) ?? const [];
    if (raw.isEmpty) return false;

    final remaining = <String>[];
    var delivered = false;
    for (final item in raw) {
      final pending = PendingCheckin.fromRpcParams(
          jsonDecode(item) as Map<String, dynamic>);
      final result = await _send(pending);
      if (result == null) {
        remaining.add(item);
      } else {
        // I odmítnutí serverem je konečné, další pokus by dopadl stejně.
        delivered = true;
      }
    }
    await prefs.setStringList(_queueKey, remaining);
    return delivered;
  }

  /// null = síť nedostupná, zkusit později.
  static Future<CheckinResult?> _send(PendingCheckin p) async {
    try {
      await Supabase.instance.client.rpc('check_in', params: p.toRpcParams());
      return CheckinResult.sent;
    } on PostgrestException catch (e) {
      return e.message.contains('outside_geofence')
          ? CheckinResult.outsideGeofence
          : CheckinResult.rejected;
    } on SocketException {
      return null;
    } on TimeoutException {
      return null;
    } on AuthException {
      return null;
    }
  }

  static Future<void> _enqueue(PendingCheckin p) async {
    final prefs = await SharedPreferences.getInstance();
    final queue = prefs.getStringList(_queueKey) ?? <String>[];
    await prefs.setStringList(_queueKey, [...queue, jsonEncode(p.toRpcParams())]);
  }

  static Future<Position?> _position() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on TimeoutException {
      return null;
    } on LocationServiceDisabledException {
      return null;
    }
  }
}
