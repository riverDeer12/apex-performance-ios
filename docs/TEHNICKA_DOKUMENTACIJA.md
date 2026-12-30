# Apex Performance iOS – tehnička dokumentacija

Aplikacija za iPhone (i iPad) studija za personalne treninge Apex Performance: termini, paketi, treninzi, napredak, poruke i obavijesti za klijente, trenere i administratore. Ovaj repozitorij sadrži samo iOS aplikaciju; podaci dolaze s backenda (`apex-performance`, ASP.NET Core API). Postoje i web aplikacija (`apex-performance-web`, Angular) i Android aplikacija (`apex-performance-android`, Jetpack Compose) koje rade nad istim API-jem.

Povezani dokumenti u repozitoriju:

- [`docs/testflight.md`](testflight.md) – TestFlight build iz GitHub Actionsa, test i App Store varijanta, tajne (na engleskom).
- [`docs/KORISNICKI_PRIRUCNIK.md`](KORISNICKI_PRIRUCNIK.md) – korisnički priručnik.
- [`CLAUDE.md`](../CLAUDE.md) – postupak izdavanja na App Store, screenshotovi, What's New, `STATUS.md`.

## Sadržaj

1. [Pregled](#1-pregled)
2. [Arhitektura](#2-arhitektura)
3. [Podatkovni model](#3-podatkovni-model)
4. [Moduli i ekrani](#4-moduli-i-ekrani)
5. [Obavijesti, Live Activity, widget, Apple Health](#5-obavijesti-live-activity-widget-apple-health)
6. [Konfiguracija](#6-konfiguracija)
7. [Build i deploy](#7-build-i-deploy)
8. [Testovi](#8-testovi)
9. [Poznata ograničenja i nalazi](#9-poznata-ograničenja-i-nalazi)

---

## 1. Pregled

### Korisnici i uloge

Uloga dolazi iz JWT tokena (claim `role`), a dozvole iz claima `permissions`. Aplikacija razlikuje:

| Uloga u tokenu | Tko je | Što vidi |
|---|---|---|
| `Client` | klijent studija | Početna, Termini (ili Zahtjevi), Treninzi, Profil; poruke s trenerom |
| `Coach` | trener | Termini, Treninzi, Vježbe, Klijenti, Profil; poruke s klijentima |
| ostale (npr. `Administrator`) | osoblje / administrator | kao trener, ali bez poruka; vidi sve klijente i treninge (filtrira API) |

Dozvole koje aplikacija provjerava (`Core/Constants/Permissions.swift`): `CanGetClients`, `CanGetAppointments`, `CanCreateAppointment`, `CanGetAppointmentRequests`. Odobravanje i odbijanje termina i zahtjeva smije svatko tko nije klijent (`AuthManager.canApproveAppointments`). Konačnu provjeru prava uvijek radi API.

### Tehnologije (iz projekta)

| Što | Verzija / detalj |
|---|---|
| Jezik | Swift (jezični način `SWIFT_VERSION = 5.0`), SwiftUI |
| Minimalni iOS | 17.5 (`IPHONEOS_DEPLOYMENT_TARGET`) |
| Paketi (Swift Package Manager) | `firebase-ios-sdk` 12.12.0 – proizvodi `FirebaseMessaging` (push) i `FirebaseCrashlytics` (izvješća o rušenju) |
| Apple okviri | ActivityKit (Live Activity), WidgetKit (widget), AppIntents (gumb „Završi trening”), HealthKit, Charts, StoreKit (stranica za ažuriranje), PhotosUI, Network |
| Jezici sučelja | hrvatski (izvorni), engleski, talijanski, njemački – `Resources/Localizable.xcstrings` |
| Build i izdavanje | Xcode na GitHub Actions `macos-latest`, fastlane (`Gemfile`, `fastlane/Fastfile`) |

### Struktura repozitorija

| Putanja | Sadržaj |
|---|---|
| `ApexPerformance/ApexPerformanceApp.swift`, `ContentView.swift` | ulazna točka, prijava ↔ glavni ekran |
| `ApexPerformance/App/` | `AppDelegate` (Firebase, push, kategorije obavijesti), `AppEnvironment` (adresa API-ja) |
| `ApexPerformance/Core/Networking/` | `APIClient`, `AuthManager`, `ChatHub`, `PushTokenService`, `TrainingSaveQueue`, `DemoAPI` (samo Debug) |
| `ApexPerformance/Core/LiveActivity/` | Live Activity treninga i registracija push tokena za nju |
| `ApexPerformance/Core/Utilities/` | jezik, usmjeravanje obavijesti, provjera ažuriranja, widget, Apple Health, datumi |
| `ApexPerformance/Core/Storage/KeychainService.swift` | JWT u Keychainu |
| `ApexPerformance/Models/` | modeli (Decodable) i pozivi API-ja vezani uz model |
| `ApexPerformance/Features/` | ekrani po područjima (Home, Appointments, Workouts, Clients, Chat, BodyMeasurements, FunctionalMovementScreens, UserProfile) |
| `ApexPerformance/Components/` | zajedničke komponente (kartice, tostovi, kotačić za brojeve, mapa mišića…) |
| `ApexPerformance/Config/` | `.xcconfig` datoteke (varijanta, adresa API-ja) i Firebase konfiguracija test aplikacije |
| `ApexPerformance/Resources/` | prijevodi, slike, font Michroma, uvodni video |
| `TrainingActivity/` | widget ekstenzija: Live Activity treninga i widget početnog zaslona |
| `ApexPerformanceTests/` | unit testovi (XCTest) |
| `ApexPerformanceUITests/` | UI testovi, uključujući App Store screenshotove |
| `fastlane/` | lane-ovi za TestFlight i App Store te tekstovi What's New |
| `.github/workflows/` | TestFlight, screenshotovi, App Store listing, Store status, Age rating, Resubmit for review |

---

## 2. Arhitektura

### Ulaz i tok

1. `ApexPerformanceApp` postavlja jezik (`AppLanguage.apply()`), font navigacije, u Debugu po potrebi uključuje `DemoAPI` i prikazuje uvodni video (`SplashView`).
2. `AppDelegate` konfigurira Firebase, traži dozvolu za obavijesti, registrira kategoriju podsjetnika za završetak treninga i pokreće `LiveActivityPushService`. Crashlytics je u Debug buildovima isključen.
3. `ContentView` prikazuje `LoginView` ili `HomeView` ovisno o `AuthManager.isAuthenticated`. Pri pokretanju i povratku u prvi plan: provjera sesije, slanje treninga koji čekaju (`TrainingSaveQueue`), usklađivanje Live Activityja, sinkronizacija treninga iz Apple Healtha, osvježavanje broja obavijesti te provjera nove verzije u App Storeu (`AppUpdateChecker`, javni iTunes lookup API).
4. `HomeView` gradi `TabView` prema ulozi i dozvolama, otvara poruke (sheet), zvonce obavijesti i prozor pravila suradnje, te otvara ekran na koji vodi dodirnuta obavijest (`NotificationRouter`).

### Komunikacija s backendom

- Bazna adresa: ključ `API_URL` u `Info.plist`, popunjen iz `.xcconfig` (vidi [Konfiguracija](#6-konfiguracija)). Sve putanje su relativne na nju (npr. `trainings`, `appointments/my-requests`).
- `APIClient` (`Core/Networking/ApiClient.swift`): JSON, zaglavlje `Authorization: Bearer <JWT>`, datumi ISO 8601 s milisekundama ili bez njih. Odgovor `401` na prijavljeni zahtjev objavljuje `sessionExpired`, a `AuthManager` odjavljuje korisnika i na prijavi prikazuje „Sesija je istekla”. Ostali ne-2xx odgovori pretvaraju se u `ApiError.validation` (tijelo `ApiErrorResponse`) ili `ApiError.server`.
- `mapError` (`NetworkErrorHandler.swift`) pretvara greške u prevedenu poruku. API šalje kodove grešaka (npr. `1000`, `1001`, `1300`, `1500` – previše pokušaja) koji su ključevi u `Localizable.xcstrings`.
- Poruke u stvarnom vremenu: `ChatHub` spaja se WebSocketom na SignalR hub `hubs/chat` (JSON protokol, bez SignalR paketa) i prima događaje `MessageReceived`, `MessagesRead`, `ConversationUpdated`; ping svakih 15 s, ponovno spajanje nakon 1, 3, 10 i 30 s.
- Push: Firebase Cloud Messaging. Token se šalje na `POST fcm-tokens` (s platformom, verzijom aplikacije i jezikom, da backend šalje obavijesti na jeziku aplikacije); pri odjavi se token briše.
- Live Activity tokeni: `PUT live-activity-tokens`, pri odjavi `POST live-activity-tokens/remove` (detalji u backendu, `docs/LIVE_ACTIVITY_PUSH.md`).

Web i Android aplikacija ne komuniciraju s iOS aplikacijom izravno; sve ide preko istog API-ja. Neke se stvari namjerno ponašaju „kao na webu” (numeracija super serija, tempo, filtri treninga), a predložak za uvoz vježbi poslužuje web aplikacija na istom hostu kao API.

### Glavni endpointi koje aplikacija koristi

| Područje | Endpointi (relativno na `API_URL`) |
|---|---|
| Prijava i račun | `POST authentication/login`, `POST authentication/forgot-password`, `POST authentication/change-username`, `POST users/reset-password`, `GET/PUT profile`, `PUT/DELETE profile/picture`, `GET users/{id}/picture` |
| Termini | `GET/POST appointments`, `GET appointments/my-requests`, `POST appointments/approve/{id}`, `…/decline/{id}`, `…/cancel/{id}`, `POST recurring-appointments/generate-next-week`, `POST time-slots/available`, `GET appointment-types` |
| Zahtjevi | `GET appointment-requests`, `GET appointment-requests/pending`, `POST …/approve/{id}`, `POST …/decline/{id}`, `POST …/cancelation/{id}` (razlog), `POST …/join/{id}` |
| Klijenti i treneri | `GET/POST clients`, `GET/PUT clients/{id}`, `GET clients/current-client`, `GET coaches/all`, `coaches/client`, `coaches/current-coach` |
| Treninzi | `GET/POST trainings`, `PUT/DELETE trainings/{id}`, `PUT trainings/{id}/completion`, `PUT trainings/{id}/times`, `PUT trainings/{id}/heart-rate`, `GET trainings/{id}/session`, `training-templates` (+ `/{id}`, `/{id}/assign`), `GET personal-records` |
| Vježbe | `workouts` (+ `/{id}`, `/{id}/favorite`, `/suggested`, `/guess-muscles`, `/import`), `GET workout-types` |
| Napredak | `body-measurements`, `functional-movement-screens`, `client-goals` (+ `/my`, `/{clientId}`), `monthly-reviews`, `external-activities` |
| Ostalo | `chat/…` (razgovori, poruke, slike, blokiranje, prijava), `notifications` (+ `/read-all`), `rules`, `rules/accept`, `fcm-tokens`, `live-activity-tokens` |

Radnje koje mijenjaju podatke, a ne šalju ništa (odobri, odbij, otkaži, pridruži se, generiraj sljedeći tjedan), idu `POST`-om s praznim JSON tijelom `{}` (`APIClient.emptyBody`). Točne metode i tijela zahtjeva vidljivi su u modelima (`Models/`) i ekranima; ugovor API-ja dokumentiran je u backend repozitoriju.

### Autentikacija i sesija

- Prijava: `AuthManager.sendLoginRequest(username:password:profile:)` → `LoginResponse` (`token`, `profile`, `profiles`). Trener dobiva `profiles` ["Coach","Client"] pa `LoginView` (`confirmationDialog`) pita „Kako se želiš prijaviti?”: Kao trener zadržava prvi token, Kao klijent šalje prijavu ponovno s `profile: "Client"` (token s ulogom Client i trenerovim vlastitim klijentskim profilom; nova prijava završava prvu sesiju), Natrag ništa ne sprema. Bez `profiles` (klijent, stariji API, demo) prijava ide odmah. Token se sprema u Keychain (`KeychainService`, servis `software.rdd.jwt`, dostupnost „nakon prvog otključavanja” da bi Live Activity pokrenuta pushom mogla raditi i na zaključanom mobitelu).
- `JWTDecoder` lokalno čita `name`, `sub` (id korisnika), `role`, `permissions` i `exp`; potpis ne provjerava (to radi API). Istekao token pri pokretanju ili povratku u prvi plan znači odjavu.
- Odjava briše token, uklanja Live Activity tokene s backenda, gasi Live Activityje i postavlja widget na „Prijavi se u Apex”.
- Klijent koji mora prihvatiti pravila suradnje (`GET rules`, `needsAcceptance`) ne može koristiti aplikaciju dok ih ne prihvati ili se ne odjavi.

### Jezik i izgled

- `AppLanguage`: Jezik uređaja, Hrvatski, English, Italiano, Deutsch. Izbor se sprema u `UserDefaults` (`appLanguage`), tekstovi se mijenjaju odmah (vlastiti `Bundle` podrazred), a FCM token se ponovno registrira s novim jezikom.
- Nazivi vježbi su višejezični (`LocalizedText`, ključevi `HR`, `EN`…): prikazuje se jezik aplikacije, inače engleski (hrvatski za hrvatski), inače bilo koji postojeći.
- Izgled: Sustav / Svijetli / Tamni (`AppAppearance`), postavlja se na prozore.

---

## 3. Podatkovni model

Aplikacija nema lokalnu bazu; podaci se svaki put učitavaju s API-ja. Lokalno se čuvaju samo:

| Što | Gdje |
|---|---|
| JWT | Keychain |
| Treninzi spremljeni bez veze | `Application Support/pending-trainings.json` (`TrainingSaveQueue`) |
| Jezik, izgled, zadnji FCM token, proslavljeni rekordi, Apple Health oznake i sidro sinkronizacije | `UserDefaults` |
| Podaci za widget (`HomeWidgetSnapshot`) | zajednički `UserDefaults` App Grupe `group.<bundle id>` |
| Treninzi pokrenuti na ovom iPhoneu (za Live Activity) i sesije više klijenata | `UserDefaults` |

Glavni modeli (`ApexPerformance/Models/`):

| Model | Značenje i pravila |
|---|---|
| `Appointment` | termin: početak, kraj, `TimeSlot`, status (`Approved`, `Pending`, `Cancelled`, `InProgress`), klijenti, treneri. `isActive` = odobren i u budućnosti; `isCompleted` = odobren i prošao. |
| `AppointmentRequest`, `SentAppointmentRequest` | zahtjev za otkazivanje (`cancelation-request`) ili pridruživanje (`join-request`); klijentu se i vlastite rezervacije prikazuju kao zahtjevi „Novi termin” (`InProgress` se prikazuje kao odobren). |
| `Client`, `UserProfile` | klijent: ime, kontakt, `credits` (preostali termini), `plan` (`PrivateCoaching`, `OnlineCoaching`, `Membership`), `doneThisMonth`. |
| `PackageSummary` (`MyPackageView.swift`) | paket = odrađeno ovaj mjesec + rezervirano + za rezervaciju (krediti se skidaju kad se termin odobri). |
| `Training` | trening klijenta: vježbe (`Exercise`) sa serijama (`ExerciseSet`: ponavljanja, kg, drop set, trajanje, udaljenost), `startedAt`/`endedAt`, puls (`HeartRate`), `sessionId` za više klijenata u istom terminu. `signature` (`createdBy`, `startedBy`, `endedBy`, `completedBy`; `SignaturePerson` s `name` i `role`: `Coach`, `Client`, `Administrator` ili `Staff`, `name` je nil za osoblje prikazano klijentu) dolazi u popisima treninga; `savedByStaff` je istina kad ga je napravio administrator ili osoblje. „U tijeku” = pokrenut, a nije završen. |
| `TrainingTemplate` | predložak treninga (iste vježbe i serije), dodjela klijentima stvara planirane treninge. |
| `Workout`, `WorkoutType` | vježba: višejezični naziv i opis, video (YouTube), mišići, kategorija (`MobilityFlexibility`, `StrengthConditioning`), vrsta tempa (`PerKm`, `Per500m`, `Kmh`), favorit po korisniku. |
| `PersonalRecord` | rekord: `MaxWeight`, `EstimatedOneRepMax`, `LongestDuration`, `LongestDistance`, `FastestPace`; računa ga API iz odrađenih treninga. |
| `BodyMeasurement`, `FunctionalMovementScreen` | tjelesne mjere (visina, težina, opsezi) i FMS procjena. |
| `ClientGoal`, `MonthlyReview` | cilj i plan klijenta, mjesečni osvrt trenera. |
| `ExternalActivity` | aktivnost s drugog uređaja (Apple Health / Health Connect): vrsta, trajanje, udaljenost, kalorije, puls. |
| `ChatConversation`, `ChatMessage`, `ChatContact` | razgovor trener–klijent, poruke (tekst, slika/GIF, podijeljena vježba), uključenost i blokiranje. |
| `CooperationRules` | verzija pravila suradnje, PDF po jeziku, je li prihvaćeno. |
| `ClientLockStatus` | `isLocked` iz `clients/current-client`: potrošen paket (pravilo je u API-ju); bez polja aplikacija ostaje otvorena. |
| `Profile` | račun (korisničko ime, e-mail, uloge, tip profila, slika). |

Brisanja treninga, vježbi i predložaka su na API-ju „soft delete”.

Pravila izračunata u aplikaciji (pokrivena testovima):

- **Novi rekord** (`TrainingRecords.newRecords`): najteža normalna serija (bez drop setova) teža od svih ranijih serija iste vježbe istog klijenta u odrađenim ili pokrenutim treninzima; vježba rađena prvi put nije rekord. Klijentu se prikaže jednom (`shouldCelebrate`).
- **Pristup biblioteci vježbi** (`WorkoutLibraryAccess`): Private coaching → samo mobilnost i istezanje; Online coaching → sve; Membership ili bez plana → nema biblioteke.
- **Numeracija**: vježbe „1.”, „2a”, „2b” za super serije (`SupersetLabels`); drop set pripada seriji prije sebe (`setNumbers`).
- **Tempo**: `SetPace` – udaljenost u m/km s decimalnim zarezom, tempo /km, /500 m ili km/h.
- **Aktivnost s drugog uređaja** koja pokriva više od pola Apex treninga smatra se tim treningom i ne šalje se (`ExternalActivity.overlapsTraining`).

---

## 4. Moduli i ekrani

### Kartice po ulozi (`HomeView.availableTabs`)

| Kartica (hr) | Klijent | Trener / administrator | Ekran |
|---|---|---|---|
| Početna | da | – | `ClientHomeView` |
| Termini | da (s dozvolom `CanGetAppointments`, inače **Zahtjevi**) | da (s dozvolom, inače **Zahtjevi** ako ima `CanGetAppointmentRequests`) | `AppointmentsView` / `AppointmentRequestsView` |
| Treninzi | da – odrađeni treninzi i aktivnosti | da – treninzi svih klijenata | `CompletedTrainingsView` / `StaffTrainingsView` |
| Vježbe | – (klijent ima biblioteku s Početne) | da | `WorkoutsView` |
| Klijenti | – | da | `ClientsView` |
| Profil | da | da | `UserProfileView` |

Na vrhu ekrana kartica su gumb za poruke (klijent i trener) i zvonce obavijesti (klijent i osoblje s terminima). Dodir na otvorenu karticu vraća je na prvi ekran (`TabRoots`).

### Pregled modula

| Modul | Datoteke | Što radi | Tko |
|---|---|---|---|
| Prijava | `Features/LoginView.swift` | korisničko ime i lozinka, izbor profila trenera (trener / klijent), zaboravljena lozinka (e-mail s poveznicom), izbor jezika | svi |
| Početna klijenta | `Features/Home/ClientHomeView.swift` | pozdrav, sljedeći trening s odbrojavanjem, rezervacija, Moj paket, cilj i plan, prečaci (Moji treninzi, Napredak, biblioteka vježbi), dnevni pregled iz Apple Healtha | klijent |
| Moj paket | `Features/Home/MyPackageView.swift` | odrađeno, rezervirano, za rezervaciju; nadolazeći termini | klijent |
| Pravila suradnje | `Features/Home/CooperationRulesView.swift` | obavezno prihvaćanje (PDF, roditelj/skrbnik maloljetnika, samostalni dolazak 14–18 g.) | klijent |
| Potrošen paket | `Features/Home/HomeView.swift` (`ClientLockedView`, `checkLock`) | klijent s `isLocked` ima samo tabove Početna (poruka i gumb na profil) i Profil, bez chata i zvonca; provjera pri otvaranju i povratku u prvi plan | klijent |
| Obavijesti | `Features/Home/NotificationsView.swift` | popis obavijesti, nepročitane, označi sve kao pročitano, obriši pročitane | klijent, osoblje |
| Termini | `Features/Appointments/AppointmentsView.swift` | osoblje: „Danas” (današnji termini, treninzi u tijeku, zahtjevi) ili kalendar; odobravanje/odbijanje; generiranje rasporeda za sljedeći tjedan (trener). Klijent: kalendar svojih termina i termina na čekanju | svi |
| Novi termin | `CreateAppointmentView.swift` | dan, trener, slobodna vremena, vrsta termina, klijenti. Klijent rezervira od sutra; zauzeti termin klijent može zatražiti za pridruživanje, osoblje dodaje klijente u postojeći termin | svi (s dozvolom) |
| Detalji termina | `AppointmentDetailsView.swift` | klijent šalje zahtjev za otkazivanje s razlogom; osoblje otkazuje termin | svi |
| Zahtjevi | `AppointmentRequestsView.swift`, `AppointmentRequestDetailsView.swift` | klijent: poslani zahtjevi i status; osoblje: zahtjevi na čekanju, prihvati/odbij | svi |
| Treninzi (osoblje) | `Features/Workouts/StaffTrainingsView.swift` | pretraga, filtri (status, klijent), novi trening, predlošci, osobni rekordi | trener, admin |
| Obrazac treninga | `TrainingFormView.swift`, `TrainingSessionFormView.swift`, `TrainingSession.swift` | vježbe, serije, drop set, super serija, „Prošli put”, ponovi zadnji trening, iz predloška; više klijenata u istom terminu („+ Klijent”), a kartica drugog klijenta dobije kopije vježbi unesenih ostalima (`TrainingSession.takeExercisesToCopy`); trening počinje upisom naziva; spremanje bez veze. Novi trening se sam sprema i pokreće kad aplikacija ode u pozadinu (`autosave`), osim za klijenta dodanog u već spremljenu sesiju otvorenu za uređivanje (`TrainingSessionContext.autosavesNewTraining`): taj se sprema samo gumbom Spremi i ne dobiva kopije vježbi ostalih. Zatvaranje obrasca sa sam spremljenim novim treninzima pita „Zadrži / Obriši treninge” | trener, admin |
| Vrijeme i puls | `TrainingTimesCard.swift` | početak/kraj treninga, puls s klijentovog mobitela | osoblje bilježi, klijent vidi |
| Predlošci | `TrainingTemplatesView.swift` | izrada, uređivanje, brisanje, dodjela klijentima za datum | trener, admin |
| Treninzi klijenta | `CompletedTrainingsView.swift`, `ExternalActivityViews.swift`, `TrainingsCalendarView.swift` | treninzi u tijeku i odrađeni, aktivnosti s drugih uređaja, proslava novog rekorda; trener kao klijent (`Profile.isCoachInClientProfile`) još i planirane, mjesečni kalendar (`TrainingsMonthCalendar`, logika `TrainingCalendar`) i uvoz iz .xlsx/.csv (`TrainingImportSheet`, `POST trainings/import`, predložak `GET trainings/import/template`; `.numbers` samo uputa za izvoz) | klijent |
| Napredak | `TrainingProgressView.swift`, `PersonalRecordsView.swift`, `BodyMeasurements/ClientProgressView.swift`, `BodyProgressView.swift` | grafovi volumena i ponavljanja, treninzi po tjednu, raspodjela po mišićima, rekordi, tjelesne mjere, mjesečni osvrt | klijent, osoblje |
| Vježbe | `WorkoutsView.swift`, `WorkoutDetailView.swift`, `WorkoutEditView.swift` | pretraga, kategorije, favoriti, nova vježba (hr/en naziv, YouTube video, mišići, tempo), uvoz iz Excela (rezultat e-mailom) | trener, admin; klijent čita prema planu |
| Klijenti | `Features/Clients/*` | popis s pretragom i filtrom plana, novi klijent, detalji (podaci, plan, preostali termini, zadnje plaćanje, treninzi, aktivnosti, cilj i plan, mjesečni osvrti, tjelesne mjere, FMS, poruke) | trener, admin |
| FMS | `Features/FunctionalMovementScreens/` | procjena 7 testova + X test i opis | trener, admin |
| Poruke | `Features/Chat/*`, `Core/Networking/ChatHub.swift` | razgovori trener–klijent, slike i GIF-ovi (do 10 MB), dijeljenje vježbe, trener uključuje/isključuje, klijent blokira, prijava administratoru | klijent, trener |
| Profil | `Features/UserProfile/*`, `ChangePasswordView.swift`, `ChangeUsernameView.swift` | podaci, profilna slika (do 2 MB), uredi profil, promjena korisničkog imena i lozinke, jezik, izgled, prihvaćena pravila, odjava | svi |

---

## 5. Obavijesti, Live Activity, widget, Apple Health

### Push obavijesti

`AppDelegate` prima FCM obavijesti; dodir prosljeđuje `NotificationRouter`, koji otvara karticu:

| `type` | Otvara |
|---|---|
| `training`, `training_end_reminder` | Treninzi, taj trening (`trainingId`) |
| `chat_message` | Poruke, taj razgovor (`conversationId`) |
| `appointment_request` | Zahtjevi (ili Termini kad nema kartice Zahtjevi) |
| `appointment_updated` | Termini |
| `appointment_reminder` | Termini, taj termin (`appointmentId`) |
| `body_measurement` | Napredak klijenta / Klijenti kod osoblja |
| `client_goal`, `monthly_review` | Početna |
| `monthly_review_reminder` | Klijenti |
| `package_reminder` | Moj paket |

Podsjetnik da trening traje već sat vremena ima kategoriju `TRAINING_END_REMINDER` s radnjom „Završi trening” (`END_TRAINING`) koja trening završava bez otvaranja aplikacije. Poruka razgovora koji je otvoren na ekranu ne prikazuje se kao banner. Popis obavijesti dolazi s `GET notifications` (backend `docs/NOTIFICATIONS_API.md`).

### Live Activity treninga

- Atributi: `TrainingActivityAttributes` (dijeli se s ekstenzijom `TrainingActivity`). Prikaz na zaključanom zaslonu i u Dynamic Islandu: naziv, klijent(i), vrijeme od početka, gumb „Završi trening” (`EndTrainingIntent`; nema ga na klijentovu iPhoneu).
- Trenerov iPhone pokreće aktivnost čim se upiše naziv novog treninga (iOS dopušta pokretanje samo u prvom planu) i povezuje je s treningom nakon spremanja. Na klijentovu i trenerovim drugim uređajima aktivnost pokreće backend pushom (push-to-start token, iOS 17.2+).
- `LiveActivityLogic` sadrži odluke bez ActivityKita (duplikati, smije li popis s poslužitelja završiti aktivnost, što ponovno pokrenuti) i pokriven je testovima. Aktivnost starija od 12 sati se ne prikazuje.
- Dodir otvara `apexperformance://training/<id>`.

### Widget početnog zaslona (`TrainingActivity/ApexHomeWidget.swift`)

Klijent: sljedeći termin (datum, „za 2 h”, trener) i paket („5 / 12”). Trener: sljedeći današnji termin s klijentom i broj zahtjeva na čekanju. Odjavljen: „Prijavi se u Apex”. Podatke piše aplikacija (`HomeWidgetWriter`) u App Grupu; widget se osvježava svakih 15 minuta i kad se podaci promijene. Poveznice: `apexperformance://appointment/<id>`, `apexperformance://appointments`, `apexperformance://home`.

### Apple Health (samo klijent, samo iPhone)

| Što | Kako | Gdje ide |
|---|---|---|
| Puls za vrijeme treninga | najniži, najviši i prosječni između početka i kraja koje je označio trener | `PUT trainings/{id}/heart-rate` (vidi trener) |
| Treninzi drugih aplikacija (Garmin Connect, Apple Watch, Strava…) | anchored query, zadnjih 30 dana, u paketima po 100; izostavlja Apexove i one koji pokrivaju Apex trening | `PUT external-activities` (vide klijent i trener) |
| Dnevni pregled (san, koraci, aktivna energija, puls u mirovanju) | čita se na mobitelu | ne šalje se, vidi samo klijent |

Aplikacija u Apple Health ne zapisuje ništa. Na Androidu isto radi Health Connect (`source = health_connect`).

### Ostalo

- **Spremanje bez veze** (`TrainingSaveQueue`): trening spremljen bez interneta čuva se na uređaju i šalje kad se veza vrati ili aplikacija dođe u prvi plan; odbijen trening ostaje s porukom i gumbima Pokušaj ponovno / Odbaci. Treninzi drugog korisnika se nakon prijave drugim računom ne šalju.
- **Provjera ažuriranja**: usporedba verzije s App Storeom (regija uređaja, pa `hr`), prikaz stranice aplikacije unutar aplikacije.
- **Crashlytics**: samo TestFlight i App Store buildovi.

---

## 6. Konfiguracija

Vrijednosti se ne navode ovdje; nalaze se u datotekama i GitHub tajnama.

| Postavka | Gdje | Značenje |
|---|---|---|
| `APP_VARIANT` | `Config/AppVariant.xcconfig` (CI ga zadaje) | `Store` (App Store aplikacija) ili `Test` (aplikacija „Test Apex” s vlastitim bundle id-om, imenom i ikonom) |
| `APP_BUNDLE_ID_SUFFIX_*`, `APP_DISPLAY_NAME_*`, `APP_ICON_NAME_*` | isto | razlike između varijanti |
| `APP_GROUP_ID` | isto | App Grupa aplikacije i widgeta |
| `API_URL` | `Config/Debug.xcconfig`, `Config/Release.xcconfig` → `Info.plist` | Debug i Test varijanta koriste testni backend, Store varijanta produkcijski |
| `GoogleService-Info.plist`, `Config/GoogleService-Info-Test.plist` | Firebase konfiguracija za App Store i test aplikaciju |
| `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription` | `Info.plist` | tekstovi dozvole za Apple Health |
| URL shema `apexperformance` | `Info.plist` | poveznice iz Live Activityja i widgeta |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT` | GitHub Secrets | App Store Connect API ključ za potpisivanje i upload (vidi `docs/testflight.md`) |
| `-demoData` | argument pokretanja (samo Debug) | `DemoAPI` odgovara izmišljenim podacima umjesto servera (App Store screenshotovi) |
| `-uiTestResetLogin`, `-appLanguage <kod>` | argumenti pokretanja | UI testovi: počni odjavljen, zadani jezik |

---

## 7. Build i deploy

| Workflow | Okidač | Što radi |
|---|---|---|
| `TestFlight` (`testflight.yml`) | push na `production` (osim promjena samo u `*.md` i `docs/`) i ručno | `fastlane beta`: build i upload na TestFlight. Push gradi **Test Apex** (testni backend); ručno s `app: store` gradi App Store aplikaciju, po želji sa `screenshots: true` i `submit: true` (nakon pripreme verzije šalje je na pregled) |
| `App Store screenshots` (`screenshots.yml`) | ručno ili iz TestFlight store builda | najprije `DemoAPITests`, zatim UI testovi `AppStoreScreenshotTests` na iPhoneu 6.9" i iPadu 13" s `-demoData`; artefakt `AppStore-screenshots`, grana `store-screenshots` |
| `Submit for review` (`submit-review.yml`) | ručno ili iz TestFlight store builda s `submit: true` | `fastlane submit_review`: App Store verziju u pripremi (s odabranim buildom) šalje na Appleov pregled; tekstovi i screenshotovi ostaju kakvi jesu |
| `Feature screenshots` (`feature-screenshots.yml`) | push na grane `screens/**` i ručno (`test_class`) | UI test (zadano `CoachCalendarScreenshotTests`: trener kao klijent, kalendar, dan, sljedeći mjesec, Svi, uvoz, tamni kalendar; hrvatski, `-demoData -demoCoachAsClient`) na najnovijem iPhoneu Pro Max; PNG-ovi na grani `feature-screenshots` |
| `App Store listing` (`store-listing.yml`) | nakon store builda i ručno | `fastlane store_listing`: What's New iz `fastlane/whats_new/<jezik>.txt`, screenshotovi i build na verziji u pripremi; slanje na review je ručno |
| `Age rating` (`age-rating.yml`) | ručno | `.github/scripts/age-rating.js`: jedan odgovor dobne ocjene (App Information → Age Rating) na verziji u pripremi ili odbijenoj, preko App Store Connect API-ja; zadano `messagingAndChat=true` („Messaging and Chat”: Yes, Apple tražio 30. 12. 2026. jer aplikacija ima chat). Ispiše odgovore prije i poslije, ne šalje na pregled |
| `Resubmit for review` (`resubmit-review.yml`) | ručno | `.github/scripts/resubmit-review.js`: odbijenu prijavu (`UNRESOLVED_ISSUES`) ponovo šalje na pregled, kao „Resubmit to App Review”, s verzijom i buildom koje već ima. `Submit for review` to ne može jer Apple odbijenu prijavu drži otvorenom |
| `Store status` (`store-status.yml`) | svaki dan i ručno | stanje u App Storeu i TestFlightu u `store-status.json` na grani `store-status` (za dashboard) |

Grane: `production` je glavna grana; promjene idu kroz pull request. Broj builda je zadnji TestFlight broj + 1; verzija je veća od `MARKETING_VERSION` i zadnje TestFlight verzije (detalji u `docs/testflight.md`). Postupak izdavanja i What's New opisani su u `CLAUDE.md`.

Lokalno: otvoriti `ApexPerformance.xcodeproj` u Xcodeu (iOS 17.5+ simulator), shema `ApexPerformance`. Debug build radi s testnim backendom.

---

## 8. Testovi

| Cilj | Okvir | Sadržaj |
|---|---|---|
| `ApexPerformanceTests` | XCTest, pokreće se unutar aplikacije (`TEST_HOST`) | unit testovi logike i modela |
| `ApexPerformanceUITests` | XCUITest | pokretanje aplikacije i App Store screenshotovi (`AppStoreScreenshotTests`) |

Pokretanje (Xcode: Product › Test, ili):

```bash
xcodebuild test -project ApexPerformance.xcodeproj -scheme ApexPerformance \
  -destination "platform=iOS Simulator,name=iPhone 16 Pro Max" \
  -only-testing:ApexPerformanceTests
```

Na CI-ju workflow „Unit tests” (`.github/workflows/unit-tests.yml`) pokreće sve unit testove (`-only-testing:ApexPerformanceTests`) na svakom pull requestu prema `production` i na svakom pushu u `production` (najnoviji iPhone simulator, bez potpisivanja; promjene samo u `docs/`, `.md` i `fastlane/whats_new/` ga ne pokreću). Kad GitHub ne dodijeli macOS runner („The job was not acquired by Runner of type hosted even after multiple attempts”, nedostatak kapaciteta za macOS arm64), workflow „Retry runs without a runner” (`retry-without-runner.yml`, `workflow_run`) isti run pokrene ponovno (isti commit i ulazi), najviše dva puta. Isto vrijedi za store build (workflow „TestFlight”). Ponavlja se samo run u kojem nijedan posao nije dobio runner, pa ništa nije izgrađeno, učitano ni poslano Appleu; runove otkazane novim pushem ili s greškom u koracima ne dira. `DemoAPITests` se uz to pokreću i prije snimanja screenshotova.

| Datoteka | Pokriva |
|---|---|
| `AuthManagerTests`, `JWTDecoderTests` | prijava/odjava, token u Keychainu, dekodiranje JWT-a, uloge i dozvole, poruke neuspjele prijave (pogrešni podaci, previše pokušaja, greška servera), profil prijave (slanje `profile`, izbor samo kad ih je više) |
| `DemoAPITests` | demo podaci se dekodiraju u modele aplikacije, demo prijava, paket, rekordi, favoriti |
| `TrainingSessionTests` | trening više klijenata u istom terminu |
| `LiveActivityLogicTests` | odluke o Live Activityju |
| `ExternalActivityTests` | aktivnosti s drugih uređaja |
| `UserPictureTests` | poveznice profilnih slika |
| `TrainingFormatTests` | trajanje, udaljenost i tempo, brojevi serija i drop setovi, oznake super serija, dekodiranje starijeg API-ja, zahtjevi za spremanje treninga i predloška, prikaz vrijednosti rekorda, decimalni zarez/točka prema jeziku aplikacije (`AppNumber`) |
| `TrainingRecordsTests` | novi rekordi i najbolje težine, grupiranje povijesti rekorda |
| `TrainingDraftTests` | obrazac treninga: dodavanje serija i drop setova, +1 pon. / +2,5 kg, ograničenja (50 serija, 9999 kg, 500 km, bilješka 500 znakova), što se sprema |
| `ModelRulesTests` | plan i biblioteka vježbi, kategorije i pretraga vježbi, višejezični nazivi, krediti, statusi termina, cilj i plan, mjesečni osvrt, kotačići mjera, poruke, pravila suradnje |
| `AppLogicTests` | poruke grešaka, offline/otkazano, usmjeravanje obavijesti i poveznica, vraćanje kartice na prvi ekran, usporedba verzija, datumi API-ja, podaci widgeta, prazno JSON tijelo POST radnji, ID videa iz YouTube poveznica (svi oblici, samo sigurni znakovi u HTML-u playera) |
| `LocalizationTests` | svaki hrvatski tekst preveden je na en/it/de, prijevodi imaju iste zamjenske oznake (`%@`, `%lld`), postoje tekstovi za kodove grešaka API-ja |

Testovi ne zovu stvarni server.

---

## 9. Poznata ograničenja i nalazi

Uočeno pri pisanju dokumentacije i testova. Nalazi 1–9 ispravljeni su 2026-12-10 (grana `fix/preostali-nalazi`), nalaz 10 2026-12-11.

| # | Što | Gdje | Stanje |
|---|---|---|---|
| 1 | Pogrešno korisničko ime ili lozinka prikazivali su „Greška mreže. Pokušaj ponovno.” (a poruka na ekranu prijave nije se ni prikazivala) | `AuthManager.sendLoginRequest`, `LoginView` | **Ispravljeno.** `AuthManager.loginError` za 400/401 čita `ApiErrorResponse` (kod 1102, a 1202 „korisnik nije pronađen” prikazuje se isto kao 1102), za 429 kod 1500 („Previše pokušaja…”); ostalo (npr. 5xx) ostaje mrežna greška. Poruka se prikazuje ispod polja za lozinku i nestaje kad se podaci promijene. Opće greške API-ja (`generalErrors`) prikazuju se bez prefiksa polja. |
| 2 | VoiceOver oznaka gumba za povratak glasila je „Leđa” | ključ `back` | **Ispravljeno:** hr „Natrag”, it „Indietro”, de „Zurück” (it i de su također bili dio tijela). |
| 3 | Krediti su se zvali „Sredstva”, a negdje „Preostali termini” | ključevi `credits`, `%lld credits_remaining.`, `out_of_credits`, `remaining_includes_reserved %lld %lld` | **Ispravljeno:** svuda „Preostali termini” / „Nema preostalih termina” (en „Appointments left”, it „Appuntamenti rimanenti”, de „Verbleibende Termine”). |
| 4 | Neiskorišten kod i datoteke koje nisu u projektu | `ErrorMessages.swift`, `enum APIError`, `DateManager.addTimeToDate`, `Core/Extensions/Client.swift`, `Features/Appointments/AppointmentRequest.swift`, `Features/Workouts/Workouts.swift` | **Obrisano.** |
| 5 | Rezervno ime trenera „Unknown Coach” nije bilo prevedeno | `Models/Coach.swift` | **Ispravljeno:** ključ `unknown_coach` („Nepoznat trener”). |
| 6 | `print` izvan `#if DEBUG` | `JWTDecoder`, `LoginView`, `TrainingSaveQueue`, `TrainingFormView`, `TrainingTimesCard`, `TrainingLiveActivity` | **Ispravljeno:** svi ispisi su samo u Debugu. |
| 7 | Decimalni zarez ovisio je o mjestu (`SetPace` uvijek `hr_HR`, ostalo jezik uređaja) | `SetPace`, `PersonalRecordFormat`, kotačići brojeva, mjere, napredak, Zdravlje | **Ispravljeno:** svi brojevi idu kroz `AppNumber` (`AppLanguage.swift`) s jezikom aplikacije (`AppLanguage.locale`): „72,5 kg” na hr/it/de, „72.5 kg” na en. Datumi i vremena (`.formatted(date:time:)`) i dalje prate postavke uređaja. |
| 8 | Prazni testovi iz predloška Xcodea | `testExample`, `testPerformanceExample` | **Obrisano.** |
| 9 | Unit testovi nisu imali stalni CI | `.github/workflows` | **Ispravljeno:** workflow „Unit tests” (`unit-tests.yml`), vidi poglavlje 8. |
| 10 | Radnje koje mijenjaju stanje idu GET zahtjevom | odobri/odbij/otkaži termin, odobri/odbij zahtjev, pridruživanje, generiranje rasporeda (`AppointmentsView`, `AppointmentDetailsView`, `AppointmentRequestDetailsView`, `CreateAppointmentView`) | **Ispravljeno (2026-12-11):** te radnje idu `POST`-om s praznim JSON tijelom (`APIClient.emptyBody`); demo API i `DemoAPITests` isto. API još neko vrijeme prima i GET za starije verzije aplikacije. |

### Sesija iz današnjeg termina

`AppointmentDetailsView` treneru (uloga `Coach`) za današnji odobreni termin s klijentima prikazuje redak
**Trening s klijentima termina**: učita `Training.loadAll()` (za „prošli put”; bez njih se sesija ipak otvara) i otvara
`TrainingSessionFormView(clients:history:)` sa svim klijentima termina. Sesija počinje gumbom Započni kao svaka nova.
### Pristupačnost (VoiceOver)

- Gumb koji ima samo ikonu mora imati `.accessibilityLabel` (natrag, kopiraj e-mail ili broj, dodaj mjeru ili FMS,
  prethodni ili sljedeći mjesec, očisti pretragu, prikaži ili sakrij lozinku).
- Tekst koristi stilove (`.font(.subheadline)` …) pa prati Dynamic Type; `.font(.system(size:))` ostaje samo na
  ikonama u krugovima fiksne veličine i inicijalima u avataru.
