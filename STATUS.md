# Status projekta

> Ovu datoteku ažurira Claude Code na kraju svake sesije (pravila su u `CLAUDE.md`). Iz nje se puni dashboard svih projekata.

- **Projekt:** Apex Performance – iOS
- **Klijent:** Apex Performance (fitness studio)
- **Status:** Aktivan
- **Verzija:** 1.19
- **Zadnje ažurirano:** 2026-12-10

## Zadnje isporučeno
- 2026-12-10 Nalazi iz dokumentacije: jasna poruka kod pogrešne lozinke i previše pokušaja, „Natrag”, „Preostali termini”, brojevi prema jeziku aplikacije, čišćenje koda, stalni CI za unit testove
- 2026-12-09 Tehnička dokumentacija, korisnički priručnik i unit testovi
- 2026-12-09 Hrvatski tekstovi: ispravljeni tipfeleri, svuda „ti” umjesto „Vi”; poruka za previše pokušaja (1500)
- 2026-12-03 Store build 1.19: aktivnosti s drugih uređaja (Garmin, Apple Watch, Strava) iz Zdravlja
- 2026-12-03 Aktivnosti s drugih uređaja (Garmin Connect, Apple Watch, Strava…) iz Apple Healtha u Treninzima, napretku i kod trenera
- 2026-11-30 Store build 1.18: podsjetnik za paket i kao obavijest na mobitel (otvara Moj paket)

## Čeka
- Akcije termina i zahtjeva idu GET zahtjevom; prelazak na POST treba dogovoriti s backendom (na vlasniku).
- Prije sljedećeg store builda: u App Store Connectu (App Privacy) dodati Health i Fitness podatke koji se šalju na server (na vlasniku).
- Backend za aktivnosti s drugih uređaja i pravila privatnosti na webu čekaju puštanje u produkciju (na vlasniku).
- Android 1.46 na zatvorenom testiranju; za produkciju treba dovoljno testera (na vlasniku).
- Rotirati Google API ključ za slanje mailova (GitHub secret scanning). Rok 2026-11-21 je prošao, zadatak je još otvoren u Todoistu.

## Klijent
- Aplikacija je u stvarnoj upotrebi (termini, krediti i prijave klijenata).
- Zadaci i zahtjevi vode se u Todoistu, sekcija Apex Performance.
