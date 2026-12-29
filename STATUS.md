# Status projekta

> Ovu datoteku ažurira Claude Code na kraju svake sesije (pravila su u `CLAUDE.md`). Iz nje se puni dashboard svih projekata.

- **Projekt:** Apex Performance – iOS
- **Klijent:** Apex Performance (fitness studio)
- **Status:** Aktivan
- **Verzija:** 1.26 (30) živa na App Storeu · 1.27 (32) na Appleovu pregledu · 1.28 (34) na TestFlightu
- **Zadnje ažurirano:** 2026-12-29

## Zadnje isporučeno
- 2026-12-29 Nakon spremanja treninga poruka o kreditu klijenta (skinut 1, ostalo N; nije skinut i zašto; nema kredita), za sesiju jedna poruka s klijentima; brisanje javlja vraćen kredit; za sljedeću verziju
- 2026-12-29 1.28 (34) na TestFlightu (store build, bez slanja na pregled dok Apple pregledava 1.27)
- 2026-12-29 Greška 1306 (API: klijent nema dovoljno kredita) prevedena: „Klijent nema dovoljno kredita.” umjesto šifre pri odobravanju termina; za sljedeću verziju
- 2026-12-26 Današnji termin: „Trening s klijentima termina” otvara sesiju s njegovim klijentima (samo trener); za sljedeću verziju
- 2026-12-26 VoiceOver: oznake na gumbima sa samo ikonom (natrag, kopiraj, dodaj, mjesec, očisti, lozinka); za sljedeću verziju
- 2026-12-25 Trening pokazuje tko ga je napravio, pokrenuo, završio i označio odrađenim; oznaka „Nije spremio trener”; stanje riječima u popisima; „Prijavljeni ste kao …” i „Vodi: …” u sesiji; za sljedeću verziju

## Čeka
- Poruka o kreditu pri spremanju treninga radi kad je API s kreditom treninga na produkciji (sada na testu; produkcija uz odobrenje vlasnika).
- iOS 1.27: čeka Appleov pregled (na App Storeu).
- iOS 1.28 (34) (sesija iz termina, VoiceOver, poruka za grešku 1306): na TestFlightu od 29. 12.; na pregled tek kad Apple završi 1.27 (na App Storeu).
- Android 1.54 na zatvorenom testiranju; za produkciju treba dovoljno testera (na vlasniku).

## Klijent
- Aplikacija je u stvarnoj upotrebi (termini, krediti i prijave klijenata).
- Zadaci i zahtjevi vode se u Todoistu, sekcija Apex Performance.
