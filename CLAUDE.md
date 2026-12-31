# Automatka

## Účel
Appka pro rodiče dětí, které samy jezdí na kroužky: dítě na místě zmáčkne „Jsem tu“, server ověří polohu
a zahodí ji, rodič dostane push (nebo upozornění, že se dítě nepřihlásilo). Žádné průběžné sledování.
Stack podle plánu: Flutter (rodič i dítě v jedné appce) + Supabase (Postgres, PostGIS, RLS, pg_cron, pg_net).
Podklad: `Prompts/00-PLAN-init.md` (POC → MVP → hodinky), vychází z PMTrackeru.

## Build a test
```
cp .env.example .env            # doplnit z Supabase dashboardu; .env je v .gitignore
./scripts/run.sh                # flutter run s klíči z .env
./scripts/build-apk.sh          # release APK pro testery
node scripts/create-test-users.mjs   # testovací účty (SUPABASE_SECRET_KEY, nikdy do appky)
supabase db push                # migrace ze supabase/migrations/
```
CI (`.github/workflows/ci.yml`): `flutter pub get`, `build_runner`, `flutter analyze`, `flutter test`
v adresáři `app/`, Flutter 3.50.x.

## Stav a mapa
- `supabase/migrations/20261101000000_init.sql` — schéma, RLS, RPC (`pair_device`, `check_in` apod.), push triggery
- `supabase/seed.sql` — rodina Novákovi; `supabase/config.toml`
- `scripts/` — `run.sh`, `build-apk.sh`, `create-test-users.mjs`
- `.github/workflows/` — CI a `release-{ios,android}.yml` (pracují v `app/`)
- `app/` — Flutter appka pro rodiče i dítě (`lib/core`, `lib/features/{auth,child,family}`); `*.g.dart` nejsou v gitu, vygeneruje je `build_runner`
- `supabase/functions/push/` — doručení přes APNs a FCM; `scripts/test-backend.mjs` testuje backend proti lokální Supabase
- Fáze 0 je v kódu, na zařízeních neověřená: `docs/DECISIONS.md`; co zbývá: `ROADMAP.md`

## Invarianty
- Poloha se odešle jen při akci dítěte, server rozhodne „na místě / ne“ a souřadnice zahodí; rodič nikdy neuvidí trasu.
- Žádné background location v MVP, jen When In Use.
- Dětská část bez analytiky třetích stran a bez externích odkazů.
- `SUPABASE_SECRET_KEY` obchází RLS: jen pro skripty, nikdy do appky ani do gitu.

## Kam dál
`Prompts/00-PLAN-init.md` (fáze 0–4, otázky před MVP v §4, datový model §5, push §6)
