# Transactions iOS – Plan

Native iOS-app (SwiftUI) som ersätter webbappen i `../transactions-app` (React-PWA + PHP + SQLite + Clerk).
Data synkas med **CloudKit**, och **iCloud-delning (CKShare)** ersätter inloggning och den delade databasen.

Arkitekturen för synk och delning följer **samma mönster som Reseppi** (`../cookbookapp`, se dess
`docs/hushallsdelning.md`): SwiftData lokalt, egen synk med `CKSyncEngine` och en zon per hushåll som delas med en zonvid `CKShare`.

Status: utkast · Senast uppdaterad: 2026-11-26

---

## 1. Mål

- Samma kärnfunktion som webbappen: två personer (ett par) loggar utgifter och uttag i ett gemensamt konto och ser vem som ligger före.
- Ingen egen backend, ingen Clerk och inget eget konto. Identiteten är användarens Apple-ID/iCloud.
- Partnern bjuds in via iCloud-delning (länk via Meddelanden, AirDrop och liknande).
- Appen fungerar helt offline och synkar när nätet är tillbaka. Det ersätter webbappens `sync.service`, `db.service` (IndexedDB) och konflikthantering.
- Befintlig data från webbappen går att migrera in.

### Ej mål (v1)

- Android- eller webbklient.
- Fler än ett hushåll per användare (modellen tillåter det senare, precis som i Reseppi).
- Budgetar, återkommande transaktioner och notiser (se kapitel 10, Framtid).

---

## 2. Funktioner att porta från webbappen

| Webbapp | iOS |
| --- | --- |
| `TransactionsPage`: alla transaktioner, balanskort per person, `BalanceBar`, filter och sök | Flik **Översikt** |
| `MyTransactionsPage`: egna transaktioner och nettosumma | Flik **Mina** |
| `AddTransactionPage`: skapa, redigera, ta bort | Sheet **Ny/Redigera transaktion** |
| `SettingsPage` / `ProfilePage` | Flik **Inställningar**: namn, hushåll/delning, kategorier, export/import |
| Dock (Lägg till / Alla / Mina / Inställningar) | `TabView` och en tydlig "+"-knapp |
| Pull-to-refresh | `.refreshable` → `fetchChanges()` på synkmotorn |
| PWA och offline-stöd | Inbyggt: SwiftData är källan, synken sker i bakgrunden |
| Excel-export (`xlsx`) | CSV-export via `ShareLink` |

### Affärsregler (ska bevaras exakt)

- **Typer:** `expense` (utgift) och `withdrawal` (uttag). I webbappens schema och konstanter heter uttag ibland fortfarande `deposit`. I iOS används bara `expense`/`withdrawal`.
- **Belopp:** heltal i SEK, minst 1 kr (`Int`, inga decimaler).
- **Kategori:** krävs för utgifter och sätts inte för uttag.
- **"Other"-kategori:** beskrivning krävs.
- **Datum:** endast datum (ingen tid), standard är idag.
- **Netto per person:** `net = sum(expenses) − sum(withdrawals)`.
- **Skillnad mellan parterna:** `abs(net_A − net_B)`, visas som "X kr apart" eller "Equal". Stapeln visar andelen `abs(net)` per person (amber/teal).
- **Sök och filter:** Alla/Uttag/Utgifter plus fritextsök.
- Kategorier sorteras alfabetiskt i väljaren.

### Nuvarande kategorier (produktion)

Children, Groceries, Car, Other, House Renovation, Restaurant, Travel, Shopping, Bills, Deposit. Färgerna är DaisyUI-namn (`primary`, `info`, `accent` …) och mappas till SwiftUI-färger.

---

## 3. Arkitektur

```text
View → @Observable Store → repository-protokoll
                               │
                     Syncing…Repository (dekoratör) → SwiftData…Repository → SwiftData (en fil per zon)
                               │
                               └→ CloudSyncEngine ── CKSyncEngine ── CloudKit-zon "Household"
                                                                      (ägarens privata databas, delad med CKShare)
```

Samma lager som i Reseppi (`docs/architecture.md` där):

- Vyer och stores känner bara till **domänmodellerna** (plain structs, `Codable`, `Sendable`, UUID-id:n).
- Repository-protokollen är `async throws`.
- Fel går till en `AppErrorCenter` och visas som alerts, ett i taget.
- Metoder som användaren väntar på (`save`, `delete`) returnerar `Bool`. Arket stängs bara om det gick bra.

### 3.1 Lokal databas: SwiftData utan inbyggd CloudKit

- SwiftData är källan för allt som visas och fungerar offline.
- `ModelConfiguration(cloudKitDatabase: .none)`. Annars slår SwiftData på sin egen CloudKit-synk så fort appen har iCloud-entitlement, och den klarar inte delning.
- Versionerat schema (`VersionedSchema` + `SchemaMigrationPlan`) från V1, så att lättviktsmigreringar blir enkla.
- Ingen krasch vid start: kan databasen inte öppnas visas en felskärm med "Försök igen".

### 3.2 Synk: `CKSyncEngine`

Kopieras och förenklas från Reseppi `Data/CloudSync/`:

| Reseppi | Transactions | Kommentar |
| --- | --- | --- |
| `CloudSyncEngine` (+ `Scope`) | `CloudSyncEngine` | Två scopes: eget hushåll (privat databas) och anslutet hushåll (delad databas). Ingen `Personal`-zon eller bokzoner behövs. |
| `CloudLocalStore` | `CloudLocalStore` | Bygger `CKRecord` från köade ändringar, skriver inkommande poster och sparar systemfält. Mycket mindre än Reseppis (inga bilder, böcker, favoriter). |
| `RecordMapping` + `ConflictResolution` | samma | Domänmodell ↔ `CKRecord` med tolerant avkodning och testbar utan nät. |
| `Syncing…Repository` + `CloudChangeQueue` | `SyncingTransactionRepository`, `SyncingCategoryRepository`, `SyncingMemberRepository`, `SyncingHouseholdSettingsRepository` | Köar bara poster vars `modifiedAt` faktiskt ändrats. |
| `HouseholdSharing` | samma | Nästan oförändrad. |
| `HouseholdMembership` | samma | Utan favorit- och bildfält. |
| `AppSession` | samma, förenklad | Äger aktiva `AppDependencies` och bygger om vid byte av hushåll. |

Beteenden att ta med från Reseppi:

- **Utgående:** dekoratören köar `state.add(pendingRecordZoneChanges:)` och anropar `sendChanges()` direkt. En sändning i taget. Kön sparas mellan starter.
- **Inkommande:** `fetchedRecordZoneChanges` skriver direkt till SwiftData-repona (inte via dekoratörerna), sedan anropas `reload()` på berörda stores.
- **Motorns tillstånd** (`stateSerialization`) sparas i en fil per motor under `Application Support/CloudSync/`.
- **Push:** `AppDelegate` registrerar för remote notifications. Appen hämtar också när den blir aktiv och vid pull-to-refresh (tysta pushar är inte garanterade).
- **Fel:** `zoneNotFound` i egen zon skapar zonen och skickar igen. `unknownItem` skickar posten som ny. `quotaExceeded` visar "Hushållsägarens iCloud är fullt". Nätverksfel löser motorn själv.
- **Konto:** `accountStatus()` vid start. Utan iCloud körs appen helt lokalt. Vid kontobyte stoppas synken och systemfälten glöms.
- **Nya rader** får `modifiedAt = .distantPast`, så att en befintlig version i iCloud med samma id vinner. Det gäller inbyggda kategorier och hushållsinställningar.

### 3.3 Delning: en zon per hushåll

- Varje användare har från början en egen zon **`Household`** i sin privata databas.
- **Bjud in:** `HouseholdSharing.makeOwnShare()` skapar en `CKShare(recordZoneID:)` med `publicPermission = .none` och `CKAllowedSharingOptions(.readWrite, .specifiedRecipientsOnly)`. Inbjudan skickas via `ShareLink` + `CKShareTransferRepresentation`.
- **Ta emot:** `SceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` (via `UIApplicationDelegateAdaptor`) → `AppSession.receive(metadata)` → skärmen **Gå med** → `container.accept(metadata)` → öppna hushållet.
- **Anslutet hushåll** får en egen SwiftData-fil: `Households/<ägare>-<zon>/Household.store`, med motorstatus bredvid. `AppSession` stänger först det gamla hushållets motor (`shutDown`) och bygger sedan nya `AppDependencies`. Roten får ny `.id`, så vyträdet byggs om.
- **Lämna** (deltagare): radera den zonvida share-posten i den delade databasen. Det tar bara bort en själv. Därefter öppnas det egna hushållet igen.
- **Sluta dela** (ägare): radera share-posten i den privata databasen.
- **Förlorad åtkomst** (ägaren slutar dela, eller zonen försvinner): den delade motorn anropar `onHouseholdRemoved`, och appen återgår till det egna hushållet med ett meddelande.

Förenklingar mot Reseppi:

- **Inget att flytta eller kopiera vid Gå med.** Partnern har i praktiken en tom egen zon. Har den egna zonen transaktioner varnar Gå med-skärmen att de ligger kvar i det egna hushållet men inte syns medan man är med i partnerns.
- Ingen "kopiera recept vid lämna", inga personliga zoner och inga bilder.

### 3.4 Identitet: vem skapade transaktionen?

- Posttyp **`Member`** i hushållets zon: `userRecordName` (från `CKContainer.userRecordID()`; ägarens egen visas som `CKCurrentUserDefaultName` lokalt och normaliseras), `displayName` och `colorIndex` (0 = amber, 1 = teal).
- Vid start (och efter Gå med) säkerställs en `Member` för mig i aktivt hushåll, med dedupe på `userRecordName`.
- `Transaction.memberID` sätts till min Member när jag skapar en transaktion. Netto räknas per Member.
- Standardnamnet tas från `CKShare.Participant.displayName` (samma extension som i Reseppi) och kan ändras i Inställningar.

### 3.5 Behörighet: bara ägaren administrerar kategorier

**Regel:** bara hushållets ägare kan lägga till, ändra, arkivera och sortera kategorier. Deltagare kan välja kategorier på sina transaktioner men inte ändra dem.

- **Roll:** `HouseholdRole` (`.owner` / `.participant`) härleds från aktivt hushåll i `AppSession`. Eget hushåll (`membership == nil`) ger `.owner`, ett hushåll man gått med i ger `.participant`. Rollen skickas in i `AppDependencies`.
- **UI:** Inställningar → Kategorier visas bara för ägaren. Deltagaren ser istället en rad "Kategorier hanteras av <ägarens namn>".
- **Store:** `CategoryStore.save/archive/move` har `guard role == .owner` och returnerar `false`, så att regeln gäller även om en vy råkar anropa dem.
- **Seed:** bara ägaren seedar inbyggda kategorier. En deltagare som går med i ett hushåll seedar inget i det, och väntar istället på ägarens kategorier från synken.
- **Import** från webbappen görs redan av ägaren (kapitel 6).

**Begränsning i CloudKit:** en zonvid `CKShare` med `.readWrite` ger deltagaren skrivrätt till *alla* poster i zonen. CloudKit kan inte begränsa skrivrätten per posttyp, så regeln upprätthålls i appen. Som skydd mot äldre appversioner och buggar gäller:

- **Ägaren vinner för `Category`:** när ägarens motor hämtar en `Category`-post vars `lastModifiedUserRecordID` inte är ägaren, ignoreras ändringen och den lokala versionen skickas igen. Deltagarnas enheter tar emot ägarens version som vanligt. Regeln ligger i `ConflictResolution` och testas där.

**Känd begränsning:** skyddet ligger i appen, inte på servern. En ändrad klient med deltagarens behörighet kan skriva kategorier och inställningar. Ägarens enheter skriver då tillbaka sin version, vilket kan ge upprepade konflikter men aldrig att ägaren förlorar sina kategorier. För ett par som delar ekonomi räcker det. Personer (`Member`) och transaktioner får båda parter ändra och radera.

Alternativ som valts bort: kategorierna i en egen zon med en separat share där deltagare har `.readOnly`, som Reseppis bokzoner. Då upprätthåller servern regeln, men partnern får två inbjudningar att acceptera och det blir en motor/zon till att hålla reda på. Det kan införas senare utan att domänmodellen ändras.

### 3.6 Mappstruktur

```text
Transactions/
├── App/              TransactionsApp, AppDelegate, SceneDelegate, AppDependencies(+Cloud, +Sharing)
│   ├── Household/    AppSession, JoinHouseholdView, HouseholdPrompts
│   └── Stores/       TransactionStore, CategoryStore, MemberStore, AppErrorCenter
├── Domain/           Transaction, Category, Member, HouseholdSettings, BalanceCalculator, Validation
├── Data/
│   ├── Repositories/ protokoll
│   ├── SwiftData/    @Model-entiteter, SchemaV1…, SwiftData…Repository
│   └── CloudSync/    CloudSyncEngine, CloudLocalStore, RecordMapping, SyncingRepositories,
│                     HouseholdSharing, HouseholdMembership
├── Features/         Overview, MyTransactions, Editor, Settings (Household, Categories, Import/Export)
└── DesignSystem/     Theme (emerald), färgmappning, formatters (SEK, datum), komponenter
```

---

## 4. Datamodell

### Domän → SwiftData → CloudKit

Kopplingar lagras som **id** (`memberID`, `categoryID`), inte som `CKRecord.Reference`. `recordName` är domänmodellens id som sträng. Varje synkad entitet har också:

- `cloudSystemFields: Data?`: kodade systemfält (ändringstagg) från senaste synk.
- `modifiedAt: Date`: senaste lokala innehållsändring. Används vid konflikter och skickas med i posten.

| Posttyp | Fält | Kommentar |
| --- | --- | --- |
| `Transaction` | `type` ("expense"/"withdrawal"), `amount` (Int64), `note`, `day` ("yyyy-MM-dd"), `memberID`, `categoryID`, `createdAt`, `modifiedAt`, `legacyID` | `day` som sträng, som `MealPlanEntry.day` i Reseppi, så att datumet inte flyttas av tidszoner. |
| `Category` | `name`, `type`, `color`, `symbol`, `requiresNote`, `isArchived`, `sortOrder`, `modifiedAt`, `legacyID` | **Inbyggda kategorier har stabila String-id:n** (`"groceries"`, `"other"` …) så att två enheters seed inte krockar. `requiresNote` ersätter hårdkodat `name == "Other"`. Skrivs bara av ägaren (3.5). |
| `Member` | `userRecordName`, `displayName`, `colorIndex`, `modifiedAt`, `legacyUserID` | |
| `HouseholdSettings` | En post med `recordName` "settings": `name`, `currencyCode` ("SEK") | Som i Reseppi. |

Kategorier som används tas inte bort, de arkiveras (webbappen har `ON DELETE RESTRICT`). En transaktion vars `categoryID` saknas (t.ex. för att posten inte hunnit komma) visas som "Okänd kategori".

### Konflikter

Senaste ändringen vinner per post: vid `serverRecordChanged` och vid hämtning jämförs `modifiedAt`. Det räcker för den här domänen, eftersom två personer sällan redigerar *samma* transaktion samtidigt.

> CloudKit-schemat är **additivt** i Production. Posttyper och fält kan läggas till men aldrig tas bort eller byta typ. Avkodningen är tolerant (okänt eller saknat fält ger standardvärde), så att en äldre appversion kan läsa poster från en nyare.

---

## 5. Xcode- och CloudKit-konfiguration

- [x] **Bundle ID**: `com.lee-norman.transactions` (container `iCloud.com.lee-norman.transactions`). Visningsnamnet är "Transactions" tills appnamnet är bestämt. Bundle ID kan bytas fram till första TestFlight.
- [x] **Plattformar**: endast iPhone/iPad (`iphoneos iphonesimulator`, ingen Mac Catalyst). App Sandbox borttagen. iPhone endast porträtt.
- [x] **Deployment target**: iOS 27.0, samma som Reseppi.
- [x] **Swift-version**: Swift 5 med `SWIFT_APPROACHABLE_CONCURRENCY` och `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, **samma som Reseppi**, så att synkkoden kan kopieras utan ändringar. Swift 6 language mode kan slås på senare för båda apparna.
- [x] Capability **iCloud → CloudKit** och **Push** (`aps-environment`) i `Transactions.entitlements`.
- [x] **Background Modes → Remote notifications** och `CKSharingSupported = YES` i `Info.plist`.
- [x] Mallens `ContentView.swift`/`MyApp.swift` borttagna. Utvecklingsspråk `sv`, stöd för `en`.
- [x] Testtarget `TransactionsTests` (Swift Testing) och delat schema `Transactions`.
- [ ] CloudKit Console: posttyperna skapas i Development första gången de skickas. Lägg till index (`recordName` queryable) vid behov.
- [ ] **Innan TestFlight:** driftsätt schemat från Development till Production.

### 5.1 Staging-target

Hur staging fungerar i dag, och hur man släpper till TestFlight, står i [STAGING.md](STAGING.md).

Precis som Reseppi (`../cookbookapp/docs/testflight.md`) ska vanlig testning ske i en separat app, **Transactions Staging**, med egen identitet hela vägen. TestFlight-byggen av staging kan då aldrig nå riktig data, och staging-appen kan ligga bredvid produktionsappen på samma telefon.

| | Produktion | Staging |
| --- | --- | --- |
| Target / scheme | `Transactions` | `Transactions Staging` |
| Bundle ID | `com.lee-norman.transactions` | `com.lee-norman.transactions.staging` |
| CloudKit-container | `iCloud.com.lee-norman.transactions` | `iCloud.com.lee-norman.transactions.staging` |
| Entitlements | `Transactions.entitlements` | `TransactionsStaging.entitlements` (bara staging-containern) |
| Visningsnamn | Housebalance | Housebalance Staging |
| TestFlight-post | Housebalance | Housebalance Staging (separat App Store Connect-app) |

- Samma källmapp (`Transactions/` med target-membership i båda targets) och samma Info.plist. Staging kompileras med `SWIFT_ACTIVE_COMPILATION_CONDITIONS = STAGING $(inherited)`.
- `CloudSyncEngine.containerIdentifier` väljer container med `#if STAGING`. **Ingen fallback** till produktionscontainern, varken i kod eller entitlements.
- Felsökningsfunktioner (exempeldata, återställning) finns i `#if DEBUG || STAGING`. Inställningar visar en tydlig staging-markering, och gärna en egen app-ikon (t.ex. med "STAGING"-band).
- Testtargeten kör mot produktionstargeten som i dag. Staging får ett eget delat schema, `Transactions Staging.xcscheme`.
- Staging-containerns CloudKit Production innehåller bara testdata. Schemat driftsätts dit först, och till den riktiga containern först inför App Store.
- Skydd i CI (som Reseppis `ci_scripts/ci_pre_xcodebuild.sh`): bygget avbryts om staging saknar sitt bundle-ID, sin `STAGING`-flagga eller sin egen container.

**Appnamn: Housebalance** (beslut 2026-11-26), staging **Housebalance Staging**. Bundle ID:n och containrar behåller arbetsnamnet `transactions`; visningsnamnet på hemskärmen är Housebalance.

Engångssteg hos Apple, med fastlane där det går (`fastlane/Fastfile`, se nedan):

1. ✅ App ID `com.lee-norman.transactions` och `com.lee-norman.transactions.staging` finns, båda med iCloud (CloudKit) och Push (registrerade av Xcodes automatiska signering, kontrollerat 2026-11-26).
2. ✅ (staging) iCloud-containrarna `iCloud.com.lee-norman.transactions` och `iCloud.com.lee-norman.transactions.staging`: kan inte läsas eller skapas med API-nyckeln. Skapas av Xcode vid första bygget till en riktig enhet (som i Reseppi), eller i Apple Developer → Identifiers → iCloud Containers. Kontrollera att varje App ID bara använder sin egen.
3. ✅ App Store Connect-apparna Housebalance (6839777894) och Housebalance Staging (6839778243), skapade 2026-11-26: `fastlane ios create_apps`. Apples API kan inte skapa appar (svarar "The resource 'apps' does not allow 'CREATE'"), så lanen loggar in med Apple ID och ber om tvåstegskoden. Måste köras av dig i terminalen.
4. ☐ Kör staging-appen på en enhet så att schemat skapas i Development. Kontrollera det i CloudKit Console och driftsätt det till staging-containerns Production.
5. ✅ `fastlane ios staging_beta`: bygge 1 uppladdat 2026-11-26. Kontrollera att det dyker upp under Housebalance Staging → TestFlight efter Apples bearbetning.

fastlane-lanes (API-nyckel: `fastlane/app_store_connect_api_key.json`, git-ignorerad, eller `ASC_API_KEY_PATH`; samma nyckel som Reseppi fungerar):

| Lane | Gör |
| --- | --- |
| `check_setup` | Kontrollerar App ID:n, capabilities och att apparna finns (bara läsning). |
| `create_apps` | Skapar båda apparna i App Store Connect (Apple ID + tvåstegskod). |
| `staging_build` / `build` | Arkiverar och exporterar en signerad .ipa till `build/` utan uppladdning. |
| Uppladdning | Bara via Xcode Cloud: produktion vid commit på `main`, staging vid commit på `testflight` (se [STAGING.md](STAGING.md)). |

---

## 6. Migrering av befintlig data

1. **Export** från webbappens server-DB (`database-server.sqlite`) till JSON:
   ```json
   {
     "users": [{ "id": 1, "firstname": "…", "surname": "…" }],
     "categories": [{ "id": 1, "name": "Children", "type": "expense", "color": "primary" }],
     "transactions": [{ "id": 1, "user_id": 1, "category_id": 2, "type": "expense",
                        "amount": 250, "description": "…", "transaction_date": "2025-11-19",
                        "created_at": "…", "updated_at": "…" }]
   }
   ```
   Normalisera `deposit` till `withdrawal` för typen. Obs: produktionen har en *kategori* som heter "Deposit", som ska bedömas separat.
2. **Import** (Inställningar → Importera från webbappen → `fileImporter`), gjord av **ägaren** i det egna hushållet:
   - Kategorier mappas till inbyggda stabila id:n där namnet matchar, annars skapas nya.
   - Steget "Koppla personer" mappar varje `users.id` till mig eller till en platshållar-`Member` för partnern (`legacyUserID`, utan `userRecordName`).
   - När partnern går med och appen skapar deras Member, frågas om de är "Elisabeth från webbappen". Platshållaren tar då över `userRecordName`, så historiken behålls.
   - Importen går genom de synkande repona (så allt skickas) och är idempotent via `legacyID`.
3. **Verifiering:** antal transaktioner och netto per person ska stämma med webbappen.
4. **Avveckling:** webbappen körs read-only under en övergång, sedan tas backup och den stängs.

---

## 7. UI-plan (SwiftUI)

Visuell riktning, tokens och komponenter finns i [DESIGN.md](DESIGN.md). Grön header med en stor siffra, vita kort på ljusgrå bakgrund. Flikar: **Översikt · Mina · Statistik · Inställningar**.

- **Översikt:** grön header med skillnaden som stor siffra och en "+ Lägg till"-pill. Svepbara personkort (netto, utgifter, uttag). `BalanceBar` fäst under headern (som webbappens sticky-sektion). `.searchable` + segmented filter. Lista grupperad per månad. Rad med kategori-färg/symbol, beskrivning, person och belopp (rött för utgift, grönt för uttag). Swipe to delete, tryck för att redigera.
- **Mina:** samma lista filtrerad på min Member, med `BalanceSummary` och dagremsa som snabbfilter.
- **Statistik:** Swift Charts med utgifter per månad (staplade per person) och andel per kategori (ringar).
- **Editor (sheet):** typ (segmented), belopp (`.numberPad`, "kr"-suffix), kategori (endast utgift), `DatePicker(.date)`, beskrivning (krävs om `requiresNote`). Ta bort med bekräftelse.
- **Inställningar:**
  - Mitt namn.
  - **Hushåll:** status (eget / delat med X / med i X:s), Bjud in, Hantera deltagare, Sluta dela / Lämna. Vy och texter kan lånas från Reseppis `HouseholdSharingView`.
  - Kategorier (**endast ägaren**): lägg till, ändra, arkivera och sortera. Deltagare ser "Kategorier hanteras av <ägaren>".
  - Exportera CSV, importera från webbappen.
  - iCloud-status med förklaring om delning inte går.
- Formatering: `.currency(code: "SEK")` med `sv_SE`, utan decimaler. String Catalog (sv + en). `brand`-grön som accent (DESIGN.md).

---

## 8. Faser

Ordningen följer Reseppis arbetsordning, där motsvarande steg redan är byggda.

### Fas 0: Projektgrund ✅ (2026-11-26)

- Xcode-justeringar enligt kapitel 5 och mappstruktur.
- Domänmodeller, repository-protokoll, SwiftData `SchemaV1` och `AppDependencies` (live + preview i minnet).
- Klart: `Domain/` (`Transaction`, `TransactionKind`, `Category`, `Member`, `HouseholdSettings`, `HouseholdRole`, `Day`), `Data/Repositories`, `Data/SwiftData` (entiteter med `cloudSystemFields`/`modifiedAt` redan i V1, `SwiftDataStack` med `cloudKitDatabase: .none`), `AppDependencies`, `RootView` med fyra platshållarflikar, `DatabaseErrorView` och `Theme`. 16 tester gröna.

### Fas 1: Lokal app ✅ (2026-11-26)

- Seed: inbyggda kategorier med stabila id:n, hushållsinställningar och min Member.
- Stores, Editor, Översikt och Mina.
- `BalanceCalculator` och `Validation` med Swift Testing (porta `getUserStats`, `MyTransactionsPage` och `validation.ts`).
- Klart:
  - Domän: `BuiltInCategories` (svenska namn, stabila id:n, `legacyNames` för importen), `BalanceCalculator`, `TransactionDraft` (validering), `TransactionQuery` (filter, sök utan hänsyn till skiftläge/diakritiska tecken, gruppering per månad). Domäntypen heter `TransactionCategory` (inte `Category`, som krockar med Objective-C-runtime).
  - `HouseholdSeeder`: bara ägaren seedar kategorier och inställningar; alla får sin egen Member (`CKCurrentUserDefaultName` i eget hushåll).
  - Stores: `TransactionStore`, `CategoryStore` (spärr för deltagare), `MemberStore`. `AppDependencies.bootstrap()` seedar och laddar.
  - UI: Översikt (grön header med skillnad, personkort, `BalanceBar`, fäst sök/filter, lista per månad), Mina (mitt netto), Editor (sheet med validering och ta bort), Inställningar (mitt namn, exempeldata i DEBUG).
  - DEBUG: `-exampleData YES` vid start lägger in en exempelpartner ("Kim") och transaktioner, en gång.
  - 44 tester gröna.
- Kvar till senare: statusradens text är svart på den gröna headern (fixas i Fas 6), dagremsan i Mina (Fas 6), kategoriadministration för ägaren (Fas 4 tillsammans med rollerna), svep för att ta bort (nu: kontextmeny och i editorn).

### Fas 2: RecordMapping ✅ (2026-11-26)

- `RecordMapping` + `ConflictResolution` med tester, utan nät.
- Klart: `Data/CloudSync/RecordMapping.swift` med posttyperna `Transaction`, `Category`, `Member`, `HouseholdSettings`, zonen `Household`, systemfält (koda/återanvänd) och tolerant avkodning. En transaktion med okänd typ hoppas över i stället för att gissas, eftersom en gissning skulle ge fel saldo. `ConflictResolution.winner` (senaste vinner, lika går till servern) och `acceptsCategoryChange` (ägaren vinner, 3.5). 60 tester gröna.

### Fas 3: Staging-target och synk mellan egna enheter 🟡 kod klar (2026-11-26), ej provad mot iCloud

- **Staging-target först** (5.1): target och schema `Transactions Staging`, `STAGING`-flagga, egna entitlements och container, staging-markering i Inställningar och CI-skydd. Därefter Apples engångssteg, som du gör.
- `CloudSyncEngine` (privat scope), `CloudLocalStore`, `Syncing…Repository`, push och pull-to-refresh.
- Kan släppas till TestFlight här för en person, **via staging-appen**.
- Klart:
  - Staging: target `Transactions Staging` (`com.lee-norman.transactions.staging`, `STAGING`, `TransactionsStaging.entitlements` med bara staging-containern), delat schema, `ci_scripts/ci_pre_xcodebuild.sh`, orange staging-rad i Inställningar, felsökning i `#if DEBUG || STAGING`. Kontrollerat att staging-binären bara innehåller staging-containern och produktionsbinären bara produktionscontainern.
  - Synk (`Data/CloudSync/`): `CloudSyncEngine` (portad från Reseppi, en zon per motor, `Scope.own`; `isShared`-grenarna finns redan för fas 4), `CloudLocalStore` (inkommande/utgående, konflikter per post, ägarens data), `SyncingRepositories` (köar bara verkliga ändringar). `AppDelegate` registrerar för push. Hämtar när appen blir aktiv, vid dra-för-att-uppdatera och via Inställningar → Felsökning.
  - Ägarens data = kategorier **och** hushållsinställningar (beslut 2026-11-26). Deltagare skickar dem aldrig och tar alltid emot ägarens version. Ägaren avvisar andras ändringar och gör om borttagningar.
  - Dubbletter av "Jag" från två egna enheter slås ihop deterministiskt (minsta id behålls, transaktionerna flyttas).
  - iCloud-status i Inställningar. 75 tester gröna.
- **Kvar:** Apples engångssteg (5.1) och att prova synk mellan två riktiga enheter med samma Apple-ID, med staging-appen. Simulatorn som användes var inte inloggad i iCloud, så ingen post har gått till CloudKit än.

### Fas 4: Delning 🟡 kod klar (2026-11-26), ej provad med två Apple-ID:n

- `HouseholdMembership`, en SwiftData-fil per zon och `AppSession` med byte av hushåll.
- Delad motor, `HouseholdSharing`, SceneDelegate, Gå med-skärm, Lämna/Sluta dela och förlorad åtkomst.
- Member-registrering och namn från participant.
- `HouseholdRole`: dölj kategoriadministration för deltagare, guard i `CategoryStore`, ingen seed i anslutet hushåll, "ägaren vinner" för `Category` (3.5).
- **Testa tidigt med två riktiga Apple-ID:n på två riktiga enheter.** Simulatorer räcker inte för push. Reseppis flöde är ännu inte provat mot riktiga konton, så det som hittas här gäller troligen båda apparna.
- Klart:
  - `HouseholdMembership` (zon, ägare, användarens eget `userRecordName` och valt namn), en databasfil och motorstatus per anslutet hushåll under `Households/`. `CloudSyncEngine.Scope.joined`.
  - `AppSession`: vilket hushåll som visas, ta emot inbjudan, gå med, lämna, förlorad åtkomst (både under körning och kontroll vid start). Roten byggs om vid byte. Det egna hushållet rörs aldrig: det ligger kvar i sin fil och visas igen när man lämnar. Går man med stoppas delningen av det egna hushållet (Gå med-skärmen varnar).
  - `HouseholdSharing` (zonvid `CKShare`, bara inbjudna, läs/skriv), `SceneDelegate` för inbjudningar, `HouseholdPrompts` (byter-overlay, Gå med-skärm, "Hushållet delas inte längre med dig").
  - Gå med-skärm: vem som delar, ditt namn (förifyllt från iCloud), varning om egna deltagare och egna transaktioner som inte syns medan man är med.
  - Inställningar → Hushåll: bjud in via `ShareLink` + `CKShareTransferRepresentation` (kräver att man angett sitt namn), Hantera deltagare (`UICloudSharingController`), deltagarlista, Lämna hushållet.
  - Inställningar → Kategorier (bara ägaren): lägg till, byt namn, färg, symbol, "kräver beskrivning", arkivera. Deltagare ser "Kategorierna hanteras av hushållets ägare".
  - Exempeldata aldrig i ett anslutet hushåll. 81 tester gröna.
- **Kvar:** prova hela flödet med två olika Apple-ID:n på två enheter via staging-appen (efter Apples engångssteg i 5.1): bjuda in, gå med, båda lägger till, ägaren byter kategorinamn, deltagaren lämnar, ägaren slutar dela.

### Fas 5: Migrering 🟡 kod klar (2026-11-26), riktig import ej gjord

> **Borttaget 2026-12-08:** importen från webbappen (`WebAppImport`, `WebAppImportService`, `WebAppImportView`, `scripts/export_webapp.php`) är borttagen. I stället finns **Exportera och importera** i Inställningar: exporten skriver CSV, och importen (`Domain/CSVImport.swift`, `ImportTransactionsView`) läser samma format, visar vad som läggs till och hoppar över dubletter (samma datum, typ, belopp, kategori, beskrivning och person). Importen är en wizard i steg: personer som inte finns (kanske felstavade: välj person eller hoppa över), kategorier som saknas (lägg till, välj befintlig eller utan kategori) och en sammanfattning. Steg utan något att välja visas inte. Ägaren importerar och exporterar allas transaktioner; en deltagare importerar bara sina egna. Debug- och staging-byggen har "Rensa all data" under Felsökning (bara i det egna hushållet): alla transaktioner, personer utom användaren och egna kategorier tas bort, även i iCloud, och de inbyggda kategorierna återställs. Kopplingen "Är du Kim från webbappen?" finns kvar för platshållare som redan finns.

- Exportskript i webbappen, import-UI med personkoppling och verifiering mot produktion.
- Klart:
  - `scripts/export_webapp.php`: läser webbappens SQLite (skrivskyddat, `PRAGMA query_only`) och skriver JSON (`format: housebalance-webapp-export`, `version: 1`) utan e-post och auth-id. Normaliserar `deposit` till `withdrawal`. Skriver en sammanfattning per person på stderr att jämföra med. Provat mot den lokala kopian av `database-server.sqlite`.
  - `Import/WebAppImport.swift`: avkodning med formatkontroll och en ren plan (`WebAppImporter.plan`). Kategorier mappas till de inbyggda via namn, övriga skapas som `legacy-<id>` (eller görs till uttag om ägaren väljer det, t.ex. "Deposit"). Personer blir "Jag", "Min partner" (platshållare med `legacyUserID`) eller hoppas över. Transaktioner matchas på `legacyID`, så importen kan köras om utan dubbletter. Rader med oläsbart datum hoppas över och räknas.
  - `AppDependencies+Import`: sparar via de synkande repona (allt går till iCloud) och stämmer av netto, utgifter och uttag per person mot exporten.
  - Inställningar → Importera från webbappen (bara ägaren): välj fil, vem är vem, kategorier som saknas, importera, resultat med ✓/⚠ per person.
  - Partnern: efter att ha gått med visas "Är du Kim från webbappen?" i Översikt. "Ja" gör platshållaren till partnerns person, med historiken, och slår ihop den nya personen in i den.
  - 95 tester gröna.
- **Kvar:** exportera produktionsdatabasen på servern, importera i staging-appen först och sedan i produktionsappen, jämföra summorna med webbappen, och låta partnern koppla ihop sig.

### Fas 6: Polish och release 🟡 appen klar (2026-11-26), release återstår

- Statistikfliken (Swift Charts).
- Välkomst-/Gå med-skärm i grön helskärm enligt DESIGN.md.
- App-ikon (ny, i den gröna paletten), tomma lägen, haptik, Dynamic Type och VoiceOver.
- CSV-export.
- Testa med båda via staging-appen i TestFlight. Driftsätt sedan CloudKit-schemat till produktionscontainern, gör en sista icke-destruktiv kontroll med produktions-TestFlight, kör parallellt och avveckla webbappen.
- Klart:
  - **Statistik** (`Features/Statistics`, `Domain/Statistics`): period 6 mån / 12 mån / allt; nyckeltal (utgifter denna månad, snitt per månad, uttag i perioden); utgifter per månad som grupperade staplar per person med förklaring och tryck-för-att-läsa; utgifter per kategori som liggande staplar i en färg med belopp. Följer dataviz-metoden; granskad i ljust och mörkt läge.
  - **Personfärgerna** bytta till amber `#f2a600`/`#d28e05` och aqua `#00b894`/`#00a888` (ljust/mörkt). Webbappens `#FBBF24`/`#2DD4BF` underkändes av palettvalideringen (för ljusa, kontrast ~1.7:1). Alla kontroller passerar; i ljust läge kompenseras kontrasten med förklaring, etiketter och värden i text.
  - **Välkomstskärm** i grön helskärm vid första start i eget hushåll: ange ditt namn, med hänvisning till inbjudningslänken för den som ska gå med.
  - **CSV-export** i Inställningar (semikolon, UTF-8 med BOM för Excel/Numbers; formler i anteckningar oskadliggörs).
  - **App-ikon** (grön gradient, vit vikt) och **staging-ikon** med orange "STAGING"-band, ritade av `scripts/render_app_icon.swift`. Staging-targeten använder `AppIconStaging`.
  - **Statusraden** är vit över de gröna skärmarna (Översikt, Mina, Välkommen) och systemets standard på övriga: `DesignSystem/StatusBarStyle.swift`, ett genomskinligt fönster överst vars view controller styr stilen (SwiftUI saknar API, och `toolbarColorScheme` verkar inte med Liquid Glass). Skärmarna begär stil med `.statusBarStyle(_:)`. Ett grönt band under statusraden i Översikt och Mina gör att den vita texten aldrig hamnar på vita kort när man scrollar.
  - **Dagremsan** i Mina (`DesignSystem/DayStrip.swift`): de senaste 8 veckorna, idag längst till höger med grön ram, prick på dagar med transaktioner. Tryck visar bara den dagen (`TransactionQuery.day`), tryck igen visar alla. Fäst ovanför sök och filter; egen tom vy för en dag utan transaktioner.
  - **Svep för att ta bort** (`DesignSystem/SwipeToDelete.swift`): svep åt vänster på en rad visar en röd "Ta bort"-knapp, tryck på den tar bort. Ett helt svep tar inte bort av sig självt (det går inte att ångra). En rad öppen åt gången; tryck på en öppen rad stänger den. VoiceOver-åtgärd "Ta bort". Egen komponent eftersom flödet inte är en `List`. *Borttaget 2026-12-08: borttagning sker i editorn och i kontextmenyn.*
  - **Engelska** (`Localizable.xcstrings`, källspråk svenska): alla 219 strängar översatta, med pluralformer på båda språken där antal ingår. Inbyggda kategorier skapas på ägarens språk (sedan lagrad data som delas). CSV-rubriker och färgnamn för VoiceOver översätts. Testerna körs alltid på svenska (`-AppleLanguages (sv)` i schemat).
  - Haptik när en transaktion sparas eller tas bort. Debug/staging: `-initialTab statistics` öppnar en annan flik vid start.
  - 102 tester gröna.
- **Kvar i appen:** inget planerat. Nya önskemål läggs här.
- **Kvar till release** (du):
  1. `fastlane ios create_apps` (se 5.1) och engångsstegen för iCloud-containrarna.
  2. Kör staging-appen på en enhet, kontrollera schemat i CloudKit Console och driftsätt till staging-containerns Production.
  3. Ett staging-bygge via `git push origin main:testflight`, testa allt med två Apple-ID:n (synk, inbjudan, kategorier, lämna), importera webbappens export.
  4. Driftsätt schemat till produktionscontainern, ett Production-bygge från `main` för en sista kontroll, importera i produktionsappen, kör parallellt med webbappen och stäng den.

---

## 9. Risker och öppna frågor

| Risk / fråga | Hantering |
| --- | --- |
| Egen synk = mer kod än `NSPersistentCloudKitContainer` | Accepterat för att ha samma mönster som Reseppi och kunna dela kunskap och kod. Domänen här är liten. |
| Gemensamt Swift-paket för synk? | Inte i v1. Kopiera och förenkla. Om båda apparna stabiliseras kan `CloudSyncEngine`/`HouseholdSharing` brytas ut till ett lokalt SPM-paket. |
| Rapporterade buggar i zondelning (Apples forum) | Fas 4 testas med riktiga konton tidigt, inte sist. |
| Ägarens iCloud fullt → skrivningar misslyckas för båda | `quotaExceeded`-meddelande. Datamängden är mycket liten. |
| Ägarskap kan inte flyttas | Bestäm vem som ska äga hushållet innan importen. |
| Dubbletter av Member (reinstall, två enheter) | Dedupe på `userRecordName` vid start. |
| Partnern utan iCloud | Appen fungerar lokalt. Hushållsvyn förklarar varför delning inte går. |
| Kategorin "Deposit" i produktionsdata | Bestäm vid import: behåll som utgiftskategori eller konvertera till uttag. |
| Flikar | Föreslaget: Översikt · Mina · Statistik · Inställningar (DESIGN.md). Bekräftas i Fas 1. |
| Deltagare kan tekniskt skriva kategoriposter (zonvid share är `.readWrite`) | Spärr i appen + "ägaren vinner" på ägarens enheter. Egen zon med `.readOnly`-share om det inte räcker (3.5). |
| Ska även `HouseholdSettings` (namn, valuta) vara ägarens? | Ja (beslut 2026-11-26), samma regel som för kategorier. |

---

## 10. Framtid (efter v1)

- Widget (skillnaden mellan parterna) och App Intents ("Lägg till utgift 250 kr mat").
- Kvittofoto som `CKAsset` (mönster finns för receptbilder i Reseppi).
- Fördjupad statistik (trender, jämförelse mellan år).
- "Gör upp", som nollställer skillnaden, och återkommande transaktioner.
- Notis när partnern lägger till något.
