import 'package:automatka/core/router.dart';
import 'package:automatka/features/auth/auth_provider.dart';
import 'package:automatka/features/child/checkin_service.dart';
import 'package:automatka/features/child/child_today_screen.dart';
import 'package:automatka/features/family/family_today_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('cs'));

  group('redirectFor', () {
    test('dítě se dostane jen na svou obrazovku', () {
      expect(redirectFor(AppMode.child, '/'), '/child');
      expect(redirectFor(AppMode.child, '/children'), '/child');
      expect(redirectFor(AppMode.child, '/child'), isNull);
    });

    test('nepřihlášený a nespárovaný zůstávají na veřejných cestách', () {
      expect(redirectFor(AppMode.signedOut, '/'), '/start');
      expect(redirectFor(AppMode.unpaired, '/child'), '/start');
      expect(redirectFor(AppMode.unpaired, '/pair'), isNull);
    });

    test('rodič bez rodiny jde na onboarding, s rodinou na přehled', () {
      expect(redirectFor(AppMode.needsFamily, '/'), '/onboarding');
      expect(redirectFor(AppMode.adult, '/login'), '/');
      expect(redirectFor(AppMode.adult, '/children'), isNull);
    });
  });

  test('PendingCheckin přežije serializaci fronty', () {
    final p = PendingCheckin(
      eventId: 'e1',
      placeId: 'p1',
      kind: 'arrive',
      clientTs: DateTime.utc(2026, 11, 3, 15, 2),
      lat: 50.09,
      lng: 14.45,
    );
    final back = PendingCheckin.fromRpcParams(p.toRpcParams());
    expect(back.toRpcParams(), p.toRpcParams());
  });

  test('nextEvent přeskočí kroužky, ze kterých dítě odešlo', () {
    final events = [
      {'status': 'left', 'name': 'A'},
      {'status': 'pending', 'name': 'B'},
    ];
    expect(nextEvent(events)?['name'], 'B');
    expect(nextEvent([events.first]), isNull);
  });

  test('nepotvrzený příchod je v přehledu vidět', () {
    final label = eventStatusLabel({
      'status': 'arrived',
      'verified': false,
      'arrived_at': '2026-11-03T15:02:00Z',
    });
    expect(label, contains('nepotvrzeno polohou'));
  });
}
