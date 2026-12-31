import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/push.dart';

part 'auth_provider.g.dart';

enum AppMode { signedOut, unpaired, needsFamily, child, adult }

@riverpod
Stream<AuthState> authState(Ref ref) =>
    Supabase.instance.client.auth.onAuthStateChange;

/// Režim appky podle session a profilu. Zrušené zařízení má profil null,
/// takže spadne zpět na párování.
@riverpod
Future<AppMode> appMode(Ref ref) async {
  final auth = await ref.watch(authStateProvider.future);
  final session = auth.session;
  if (session == null) return AppMode.signedOut;

  final client = Supabase.instance.client;
  final profileId = await client.rpc('get_my_profile_id') as String?;
  if (profileId == null) {
    return session.user.isAnonymous ? AppMode.unpaired : AppMode.needsFamily;
  }
  final role = await client.rpc('get_my_role') as String?;
  if (role == 'child') return AppMode.child;

  await registerPushToken();
  return AppMode.adult;
}
