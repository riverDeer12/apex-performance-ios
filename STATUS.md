# Status projekta

> Ovu datoteku ažurira Claude Code na kraju svake sesije (pravila su u `CLAUDE.md`). Iz nje se puni dashboard svih projekata.

- **Projekt:** Apex Performance – iOS
- **Klijent:** Apex Performance (fitness studio)
- **Status:** Aktivan
- **Verzija:** 1.25 (29) živa na App Storeu · 1.26 (30) na Appleovu pregledu
- **Zadnje ažurirano:** 2026-12-25

## Zadnje isporučeno
- 2026-12-25 Započni, Završi i Poništi vrijeme na treningu sesije pitaju s popisom klijenata; Poništi za Započni i Završi (poruka s gumbom); za sljedeću verziju
- 2026-12-24 Sesija počinje tek gumbom Započni (s potvrdom), ne upisom naziva; kasno dodan klijent počinje kad je dodan; prije spremanja sesije pregled po klijentu (kao Android); pozadinsko spremanje ne šalje obavijest; za sljedeću verziju
- 2026-12-23 1.26 (30) poslana Appleu na pregled (22. 12. GitHub nije imao slobodan macOS runner)
- 2026-12-22 CI: testovi i store build sami se ponovno pokreću kad GitHub ne dodijeli macOS runner; izmjene samo teksta (What's New, dokumentacija) ne pokreću testove
- 2026-12-22 Store build 1.26 s ispravkom sesije treninga; ide izravno na Appleov pregled (store build ubuduće uvijek sa slanjem na pregled)
- 2026-12-22 1.25 (29) odobrena i objavljena na App Storeu

## Čeka
- „Završi sesiju (N)” na obavijesti i Live Activityju traži promjenu API-ja i widgeta (sljedeći korak).
- Započni sesiju, pregled prije spremanja te potvrde i Poništi za vrijeme treninga su u kodu, nisu u izdanju: idu u sljedeću verziju (izdanje na vlasniku).
- iOS 1.26: čeka Appleov pregled (na App Storeu).
- Android 1.54 na zatvorenom testiranju; za produkciju treba dovoljno testera (na vlasniku).

## Klijent
- Aplikacija je u stvarnoj upotrebi (termini, krediti i prijave klijenata).
- Zadaci i zahtjevi vode se u Todoistu, sekcija Apex Performance.
