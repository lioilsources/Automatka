import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_provider.dart';

const _pairErrors = {
  'invalid_code': 'Tenhle kód neplatí. Popros rodiče o nový.',
  'too_many_attempts': 'Moc pokusů. Zkus to za chvíli.',
  'already_paired': 'Tohle zařízení už je spárované.',
};

class PairScreen extends ConsumerStatefulWidget {
  const PairScreen({super.key});

  @override
  ConsumerState<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends ConsumerState<PairScreen> {
  final _codeCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    final code = _codeCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Kód má 6 číslic');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = Supabase.instance.client;
    try {
      if (client.auth.currentSession == null) {
        await client.auth.signInAnonymously();
      }
      final result = await client.rpc('pair_device', params: {
        'p_code': code,
        'p_platform': Platform.isIOS ? 'ios' : 'android',
      }) as Map<String, dynamic>;

      if (result['ok'] == true) {
        ref.invalidate(appModeProvider);
      } else if (mounted) {
        setState(() => _error =
            _pairErrors[result['error']] ?? 'Spárování se nepovedlo.');
      }
    } on AuthException {
      if (mounted) setState(() => _error = 'Nepovedlo se připojit. Zkus to znovu.');
    } on PostgrestException {
      if (mounted) setState(() => _error = 'Nepovedlo se připojit. Zkus to znovu.');
    } on SocketException {
      if (mounted) setState(() => _error = 'Nejde internet. Zkus to znovu.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.go('/start')),
        title: const Text('Zadej kód od rodiče'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _codeCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 40, letterSpacing: 8),
                decoration: const InputDecoration(counterText: ''),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _pair,
                child: const Text('Hotovo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
