# Rozhodnutí

Plán je v `Prompts/00-PLAN-init.md`. Tady jsou odchylky od plánu, rozhodnutí
z jeho sekce 4 a výsledky Fáze 0.

## Otázky ze sekce 4

| # | Otázka | Stav |
|---|---|---|
| 4.1 | Nepotvrzený check-in | **Povoleno s příznakem.** `check_in(p_unverifiable => true)` uloží `verified = false`, souřadnice ignoruje a založí alert `unverified`. Rodič dostane jeden push s dovětkem „nepotvrzeno polohou". |
| 4.2 | Hodinky bez iPhonu (Family Setup, eSIM v ČR) | **Otevřené.** Rozhodne POC na reálných hodinkách. |
| 4.3 | Store kategorie | **Mimo Kids / Designed for Families**, dětská část bez analytiky a odkazů. |

Výchozí hodnoty pro MVP: tolerance příchodu i odchodu 15 min (`activities`),
push chodí všem dospělým v rodině, `notify_parent_ids` to umí zúžit na kroužek.

## Odchylky od plánu

**Bundle ID `com.ol1n.automatka`, ne `cz.automatka`.** Shoda s ostatními appkami
na sdílených účtech Apple a Google, viz změna v PMTrackeru.

**`profiles.id` u dítěte není `auth.users.id`.** Plán chce obojí: profil = auth
uživatel a víc zařízení na dítě. Každé zařízení má vlastní anonymní `uid`, takže
to nejde. Dítě má vlastní UUID a zařízení se napojují přes `devices.auth_uid`.
`get_my_profile_id()` řeší obě větve a hlídá `revoked_at`, odpárování proto platí
okamžitě i pro ještě platný JWT.

**Doplněné sloupce.** `alerts.event_date` a `alerts.resolved_at` (unique index a
„vyřešeno" z plánu 6 je potřebují), `checkins.event_date`,
`checkins.client_event_id` (idempotence offline fronty),
`alerts.resolved_by_checkin_id`, `families.timezone`, tolerance na `activities`
a `family_id` na všech tabulkách včetně kompozitních FK, které brání přiřazení
dítěte nebo místa z cizí rodiny.

**`pair_device` vrací JSON místo výjimky a počítá pokusy.** 6 číslic jde bez
limitu uhodnout. Po 5 chybách za 15 minut session dostane `too_many_attempts`.
Výjimka by záznam o pokusu vrátila zpět.

**`register_device` je navíc.** Rodič potřebuje uložit push token a plán pro to
RPC nemá.

**Neplatný push token se maže, nenastavuje `revoked_at`.** `revoked_at` by dítěti
zrušilo spárování kvůli pouhé rotaci tokenu.

**Push texty jsou rodově neutrální** („Anička: bez přihlášení"). Profil pohlaví
neeviduje a „se nepřihlásila" by u Kuby bylo špatně.

**Texty pushe vznikají v SQL (`push_payload`), Edge Function jen doručuje.** Dá se
to testovat bez Dena a APNs. pg_net odesílá až po commitu, funkce tedy vidí i
vyřešený alert ze stejné transakce.

**Poloha v offline frontě.** Bez signálu se souřadnice dočasně drží v zařízení
(`SharedPreferences`), aby je server mohl ověřit později, a po odeslání se mažou.
Na server ani do DB se neukládají. Check-in starší než 24 h server odmítne.

**iOS token je APNs, ne FCM.** Push jde přímo přes APNs, jak chce plán.
`firebase_messaging` se na iOS používá jen pro získání tokenu. Firebase se
konfiguruje přes `--dart-define`, takže v repu nejsou konfigurační soubory
a appka bez nich běží, jen nechodí push.

**`supabase db query --file`, ne `db execute`.** Příkaz z plánu v CLI 2.122 není.

**Migrace nespouští seed.** `[db.seed]` je vypnutý, seed potřebuje účty ze
`scripts/create-test-users.mjs`.

## Známá omezení

- Jeden výskyt kroužku za den. Dva tréninky téhož kroužku v jeden den vyžadují
  dvě `activities`.
- Pozvání druhého rodiče a babičky (MVP bod 10) zatím není. Seed je zakládá přímo.
- Flutter lokálně 3.44.4 (Dart 3.12), CI pinuje 3.47.x podle plánu. S Xcode 27.1
  lokální `flutter build ios --simulator` padá i na prázdném projektu (`does not
  contain architectures "arm64 x86_64"`), iOS build Automatky proto zatím
  neproběhl. Android debug build prošel.
- Lokální `supabase start` s `edge-runtime:v1.77.8` na tomto stroji selhává:
  binárka v image má 0 bajtů i po novém stažení. Funkce `push` byla ověřena na
  `v1.70.0`. Obejití: `supabase start -x edge-runtime`.

## Fáze 0: výsledky

| # | Riziko | Stav |
|---|---|---|
| 1 | Párování + RLS | **Prošlo lokálně** (`scripts/test-backend.mjs`, 70/70). Na reálných zařízeních čeká. |
| 2 | Push end-to-end do 5 s | Trigger → pg_net → Edge Function ověřeno lokálně. Doručení přes APNs/FCM čeká na klíče a zařízení, kód odesílání zatím nikdy neběžel proti skutečným službám. |
| 3 | Hodinky bez iPhonu | Kód v `poc/watch/` prošel typovou kontrolou, čeká na reálné hodinky. |
| 4 | GPS v hale, DDM, ZUŠ | Čeká na měření, default `radius_m` je zatím 150. |
| 5 | Offline check-in | Serverová část prošla lokálně, na zařízení čeká. |

Stavba MVP (správa míst a kroužků, pozvánky, nastavení upozornění) začíná až po
vyplnění této tabulky.
