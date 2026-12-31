import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets/error_view.dart';

part 'children_screen.g.dart';

@riverpod
Future<List<Map<String, dynamic>>> children(Ref ref) async {
  final rows = await Supabase.instance.client
      .from('profiles')
      .select('id, family_id, display_name, devices(id, platform, model, revoked_at)')
      .eq('role', 'child')
      .order('display_name');
  return rows;
}

const _platformNames = {
  'ios': 'iPhone',
  'android': 'Telefon s Androidem',
  'watchos': 'Apple Watch',
  'wearos': 'Hodinky s Wear OS',
};

class ChildrenScreen extends ConsumerWidget {
  const ChildrenScreen({super.key});

  Future<void> _addChild(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Přidat dítě'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Jméno'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zrušit'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Přidat'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;

    final client = Supabase.instance.client;
    final familyId = await client.rpc('get_my_family_id');
    await client.from('profiles').insert({
      'family_id': familyId,
      'role': 'child',
      'display_name': name,
    });
    ref.invalidate(childrenProvider);
  }

  Future<void> _showCode(BuildContext context, Map<String, dynamic> child) async {
    final code = await Supabase.instance.client.rpc(
      'create_pairing_code',
      params: {'p_child_id': child['id']},
    ) as String;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Párovací kód · ${child['display_name']}'),
        content: SizedBox(
          width: 240,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 200,
                height: 200,
                child: QrImageView(data: code),
              ),
              Text(
                code,
                style: const TextStyle(fontSize: 36, letterSpacing: 6),
              ),
              const Text('Platí 15 minut'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hotovo'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = ref.watch(childrenProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Děti')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Přidat dítě',
        onPressed: () => _addChild(context, ref),
        child: const Icon(Icons.add),
      ),
      body: children.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          error: 'Nejde načíst děti.',
          onRetry: () => ref.invalidate(childrenProvider),
        ),
        data: (rows) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final child in rows)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        child['display_name'] as String,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      for (final d in (child['devices'] as List)
                          .cast<Map<String, dynamic>>()
                          .where((d) => d['revoked_at'] == null))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(d['model'] as String? ??
                              _platformNames[d['platform']] ??
                              d['platform'] as String),
                          trailing: TextButton(
                            onPressed: () async {
                              await Supabase.instance.client.rpc(
                                'revoke_device',
                                params: {'p_device_id': d['id']},
                              );
                              ref.invalidate(childrenProvider);
                            },
                            child: const Text('Odpárovat'),
                          ),
                        ),
                      TextButton(
                        onPressed: () => _showCode(context, child),
                        child: const Text('Spárovat zařízení'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
