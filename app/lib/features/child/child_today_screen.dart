import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../shared/widgets/error_view.dart';
import 'checkin_service.dart';

part 'child_today_screen.g.dart';

@riverpod
Future<Map<String, dynamic>> myToday(Ref ref) async {
  final data = await Supabase.instance.client.rpc('my_today');
  return data as Map<String, dynamic>;
}

/// První událost dne, která ještě neskončila odchodem.
Map<String, dynamic>? nextEvent(List<dynamic> events) {
  for (final e in events.cast<Map<String, dynamic>>()) {
    if (e['status'] != 'left') return e;
  }
  return null;
}

String _time(String? iso) =>
    iso == null ? '' : DateFormat.Hm('cs').format(DateTime.parse(iso).toLocal());

class ChildTodayScreen extends ConsumerStatefulWidget {
  const ChildTodayScreen({super.key});

  @override
  ConsumerState<ChildTodayScreen> createState() => _ChildTodayScreenState();
}

class _ChildTodayScreenState extends ConsumerState<ChildTodayScreen> {
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  bool _busy = false;
  String? _message;
  bool _offerUnverified = false;
  String? _lastPlaceId;
  String? _lastKind;

  @override
  void initState() {
    super.initState();
    _flush();
    _connectivity = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) _flush();
    });
  }

  @override
  void dispose() {
    _connectivity?.cancel();
    super.dispose();
  }

  Future<void> _flush() async {
    if (await CheckinService.flush() && mounted) {
      ref.invalidate(myTodayProvider);
    }
  }

  Future<void> _press(String placeId, String kind, {bool unverifiable = false}) async {
    setState(() {
      _busy = true;
      _message = null;
      _offerUnverified = false;
      _lastPlaceId = placeId;
      _lastKind = kind;
    });
    final result = await CheckinService.press(
      placeId: placeId,
      kind: kind,
      unverifiable: unverifiable,
    );
    if (!mounted) return;
    if (result == CheckinResult.sent) HapticFeedback.mediumImpact();
    setState(() {
      _busy = false;
      switch (result) {
        case CheckinResult.sent:
          // Mimo čas kroužku se stav události nezmění, bez zprávy by dítě
          // nevidělo, že tlačítko něco udělalo.
          _message = 'Rodiče to vědí.';
        case CheckinResult.queued:
          _message = 'Odešle se, až bude signál.';
        case CheckinResult.outsideGeofence:
          _message = 'Ještě nejsi na místě.';
          _offerUnverified = true;
        case CheckinResult.noLocation:
          _message = 'Nejde zjistit polohu.';
          _offerUnverified = true;
        case CheckinResult.rejected:
          _message = 'Nepovedlo se. Zkus to znovu.';
      }
    });
    ref.invalidate(myTodayProvider);
  }

  Future<void> _sos() async {
    HapticFeedback.heavyImpact();
    try {
      await Supabase.instance.client.rpc('send_sos');
      if (mounted) setState(() => _message = 'Rodiče to vědí.');
    } catch (_) {
      if (mounted) setState(() => _message = 'SOS se nepovedlo. Zavolej rodičům.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(myTodayProvider);
    return Scaffold(
      body: SafeArea(
        child: today.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView(
            error: 'Nejde se připojit.',
            onRetry: () => ref.invalidate(myTodayProvider),
          ),
          data: _content,
        ),
      ),
    );
  }

  Widget _content(Map<String, dynamic> today) {
    final event = nextEvent(today['events'] as List<dynamic>);
    final homePlace = today['home_place_id'] as String?;
    final arrived = event?['status'] == 'arrived';

    return RefreshIndicator(
      onRefresh: () => ref.refresh(myTodayProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Ahoj, ${today['display_name']}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 20),
          if (event == null)
            const Text('Dnes už nic nemáš.', style: TextStyle(fontSize: 22))
          else ...[
            Text(
              event['name'] as String,
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
            ),
            Text(
              '${event['place_name']} · ${_time(event['starts_at'] as String)}'
              '–${_time(event['ends_at'] as String)}',
              style: const TextStyle(fontSize: 20),
            ),
            const SizedBox(height: 16),
            if (arrived)
              Text(
                'Jsi tu ✓ ${_time(event['arrived_at'] as String?)}',
                style: const TextStyle(
                  fontSize: 24,
                  color: kidArrivedColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            const SizedBox(height: 12),
            _BigButton(
              label: arrived ? 'Odcházím' : 'Jsem tu',
              color: arrived ? kidLeaveColor : kidArrivedColor,
              onPressed: _busy
                  ? null
                  : () => _press(
                        event['place_id'] as String,
                        arrived ? 'leave' : 'arrive',
                      ),
            ),
          ],
          if (_message != null) ...[
            const SizedBox(height: 16),
            Text(_message!, style: const TextStyle(fontSize: 20)),
          ],
          if (_offerUnverified && _lastPlaceId != null)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _press(_lastPlaceId!, _lastKind!, unverifiable: true),
              child: const Text('Nejde mi zjistit polohu',
                  style: TextStyle(fontSize: 18)),
            ),
          const SizedBox(height: 24),
          if (homePlace != null)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 72),
              ),
              onPressed: _busy ? null : () => _press(homePlace, 'home'),
              child: Text(
                today['home_at'] == null
                    ? 'Jsem doma'
                    : 'Doma ✓ ${_time(today['home_at'] as String?)}',
                style: const TextStyle(fontSize: 24),
              ),
            ),
          const SizedBox(height: 24),
          _SosButton(onTriggered: _sos),
        ],
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onPressed;
  const _BigButton({required this.label, required this.color, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, kidButtonHeight),
      ),
      onPressed: onPressed,
      child: Text(label, style: kidButtonTextStyle),
    );
  }
}

/// Držet 2 s, aby SOS nešlo spustit omylem v kapse.
class _SosButton extends StatefulWidget {
  final VoidCallback onTriggered;
  const _SosButton({required this.onTriggered});

  @override
  State<_SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<_SosButton> {
  Timer? _timer;
  bool _holding = false;

  void _start(_) {
    setState(() => _holding = true);
    _timer = Timer(const Duration(seconds: 2), () {
      setState(() => _holding = false);
      widget.onTriggered();
    });
  }

  void _stop(_) {
    _timer?.cancel();
    if (mounted) setState(() => _holding = false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _start,
      onPointerUp: _stop,
      onPointerCancel: _stop,
      child: Container(
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _holding ? kidSosColor.withValues(alpha: 0.7) : kidSosColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          _holding ? 'Drž dál…' : 'SOS (drž 2 s)',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
