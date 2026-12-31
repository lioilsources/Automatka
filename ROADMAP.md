# ROADMAP — Automatka

Appka pro rodiče dětí, které samy jezdí na kroužky: dítě se na místě přihlásí, rodič dostane push. Flutter + Supabase.

Rozdíl mezi plánem (`Prompts/00-PLAN-init.md`) a skutečným stavem k **31. 12. 2026**.

## Stav

- Rozestavěné: Fáze 0 (POC) je v kódu, na skutečných zařízeních neověřená (`docs/DECISIONS.md`)
- Hotovo: schéma s RLS a RPC, párování, check-in s offline frontou, přehled rodiny, Edge Function `push`, test backendu
- Sdílené balíčky: žádné; chybí Ol1n Pass, telemetrie, žádost o hodnocení

## Zbývá

- [ ] Fáze 0 na zařízení: párování, push do 5 s přes APNs a FCM (chybí klíče), přesnost GPS v halách, offline check-in, hodinky bez iPhonu
- [ ] iOS build appky zatím neproběhl
- [ ] Rozhodnout otázky před MVP: Family Setup u českých operátorů, cena (plán §4)
- [ ] Fáze 1 MVP: správa míst a kroužků, pozvánky pro další dospělé, nastavení upozornění (plán §9)
- [ ] Fáze 2 Apple Watch, fáze 3 pohodlí a růst, fáze 4 B2B a monetizace (plán §10–12)
- [ ] Před vydáním: stránky privacy a support, podpis release buildu pro Android

## Údržba

Po milníku odškrtni hotové, doplň nové a oprav datum. Podrobnosti patří do plánů, tady je jen výtah.
