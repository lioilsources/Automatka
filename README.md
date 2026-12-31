# Automatka

Appka pro rodiče, jejichž děti jezdí na kroužky samy. Dítě na místě zmáčkne
*Jsem tu*, server ověří polohu a souřadnice zahodí, rodič dostane push. Když se
dítě nepřihlásí, rodič dostane upozornění. Žádné průběžné sledování ani mapa.

Stav: Fáze 0 (POC). Plán je v [`Prompts/00-PLAN-init.md`](Prompts/00-PLAN-init.md),
odchylky a výsledky v [`docs/DECISIONS.md`](docs/DECISIONS.md).

## Struktura

| Cesta | Obsah |
|---|---|
| `supabase/migrations/` | schéma, RLS, RPC, cron, push trigger |
| `supabase/functions/push/` | doručení přes APNs a FCM |
| `app/` | Flutter appka pro rodiče i dítě, role určuje režim |
| `poc/watch/` | throwaway POC pro Apple Watch |
| `scripts/` | spuštění, build, testovací účty, test backendu |

## Lokální vývoj

Potřebuje Docker, Node a Flutter (Dart 3.12+).

```bash
cp .env.example .env                 # doplň hodnoty z `npx supabase status`
npx supabase start
node --env-file=.env scripts/create-test-users.mjs
npx supabase db query --file supabase/seed.sql
./scripts/run.sh
```

Testovací účty `jana@`, `petr@`, `babi@automatka.test`, heslo `Automatka123!`.
Párovací kódy ze seedu: Anička `111111`, Kuba `222222`.

### Testy

```bash
SUPABASE_URL=http://127.0.0.1:54321 \
SUPABASE_PUBLISHABLE_KEY=<ANON_KEY ze `supabase status -o env`> \
  node scripts/test-backend.mjs

cd app && flutter analyze && flutter test
```

## Nasazení backendu

V EU regionu Supabase zapni anonymní přihlášení (Authentication → Sign In).

```bash
npx supabase link --project-ref <REF>
npx supabase db push
npx supabase functions deploy push
npx supabase secrets set PUSH_FUNCTION_SECRET=<náhodný řetězec> \
  APNS_KEY_ID=... APNS_TEAM_ID=... APNS_TOPIC=com.ol1n.automatka \
  APNS_PRIVATE_KEY="$(cat AuthKey.p8)" \
  FCM_SERVICE_ACCOUNT="$(cat service-account.json)"
```

V SQL editoru pak ulož do Vaultu adresu funkce a stejné tajemství. Bez nich se
push přeskočí a check-in dál funguje:

```sql
SELECT vault.create_secret('https://<REF>.supabase.co/functions/v1/push', 'push_function_url');
SELECT vault.create_secret('<stejný řetězec>', 'push_function_secret');
```

## Soukromí

Souřadnice přijdou jen při stisku tlačítka, `check_in` je porovná s místem a
uloží jen výsledek. Zápis do `checkins` a `alerts` jde výhradně přes RPC.
Oprávnění vynucuje RLS, ne klient. Rodina jde exportovat (`export_family`) a
smazat včetně účtů (`delete_family`).
