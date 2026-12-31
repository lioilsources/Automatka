import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets/error_view.dart';

part 'family_today_screen.g.dart';

/// Stav přes Realtime: změna v checkins/alerts obnoví přehled.
/// RLS určuje, co klient dostane; souřadnice v tabulkách nejsou.
@riverpod
Future<Map<String, dynamic>> familyToday(Ref ref) async {
  final client = Supabase.instance.client;
  void reload(PostgresChangePayload _) => ref.invalidateSelf();
  final channel = client
      .channel('family-today')
      .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'checkins',
          callback: reload)
      .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'alerts',
          callback: reload)
      .subscribe();
  ref.onDispose(() => client.removeChannel(channel));

  final data = await client.rpc('family_today');
  return data as Map<String, dynamic>;
}

String _time(String? iso) =>
    iso == null ? '' : DateFormat.Hm('cs').format(DateTime.parse(iso).toLocal());

const alertLabels = {
  'missed_arrival': 'Bez přihlášení',
  'missed_departure': 'Bez odhlášení',
  'late_home': 'Pozdní příchod domů',
  'sos': 'SOS',
  'unverified': 'Nepotvrzeno polohou',
};

String eventStatusLabel(Map<String, dynamic> e) {
  switch (e['status']) {
    case 'arrived':
      final suffix = e['verified'] == false ? ' (nepotvrzeno polohou)' : '';
      return 'Na místě od ${_time(e['arrived_at'] as String?)}$suffix';
    case 'left':
      return 'Odešlo ${_time(e['left_at'] as String?)}';
    default:
      return 'Čeká se';
  }
}

class FamilyTodayScreen extends ConsumerWidget {
  const FamilyTodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(familyTodayProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dnes'),
        actions: [
          IconButton(
            tooltip: 'Odhlásit',
            icon: const Icon(Icons.logout),
            onPressed: () => Supabase.instance.client.auth.signOut(),
          ),
        ],
      ),
      body: today.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          error: 'Nejde načíst přehled.',
          onRetry: () => ref.invalidate(familyTodayProvider),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () => ref.refresh(familyTodayProvider.future),
          child: _list(context, ref, data),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, Map<String, dynamic> data) {
    final alerts = (data['alerts'] as List).cast<Map<String, dynamic>>();
    final children = (data['children'] as List).cast<Map<String, dynamic>>();
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final a in alerts)
          Card(
            color: cs.errorContainer,
            child: ListTile(
              title: Text(
                '${a['child_name']}: ${alertLabels[a['kind']] ?? a['kind']}',
              ),
              subtitle: a['activity_name'] == null
                  ? null
                  : Text(a['activity_name'] as String),
              trailing: TextButton(
                onPressed: () async {
                  await Supabase.instance.client.rpc('acknowledge_alert',
                      params: {'p_alert_id': a['id']});
                  ref.invalidate(familyTodayProvider);
                },
                child: const Text('Beru na vědomí'),
              ),
            ),
          ),
        if (children.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Zatím tu nejsou žádné děti. Přidejte je v záložce Děti.'),
          ),
        for (final c in children) _ChildCard(child: c),
      ],
    );
  }
}

class _ChildCard extends StatelessWidget {
  final Map<String, dynamic> child;
  const _ChildCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final events = (child['events'] as List).cast<Map<String, dynamic>>();
    final homeAt = child['home_at'] as String?;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              child['display_name'] as String,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (homeAt != null) Text('Doma od ${_time(homeAt)}'),
            const SizedBox(height: 8),
            if (events.isEmpty) const Text('Dnes nic v plánu'),
            for (final e in events)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${_time(e['starts_at'] as String)} ${e['name']} — '
                  '${eventStatusLabel(e)}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
