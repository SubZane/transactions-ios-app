# Staging: TestFlight utan riktig data

Vardagstestning görs i en separat app, **Housebalance Staging**, med egen identitet hela vägen. TestFlight-byggen av staging kan aldrig nå riktig data, och staging-appen kan ligga bredvid produktionsappen på samma telefon. Bakgrund och beslut finns i [PLAN.md](PLAN.md), avsnitt 5.1.

| | Produktion | Staging |
| --- | --- | --- |
| Xcode-schema | `Transactions` | `Transactions Staging` |
| App-target | `Transactions` | `Transactions Staging` |
| Bundle ID | `com.lee-norman.transactions` | `com.lee-norman.transactions.staging` |
| CloudKit-container | `iCloud.com.lee-norman.transactions` | `iCloud.com.lee-norman.transactions.staging` |
| Entitlements | `Transactions.entitlements` | `TransactionsStaging.entitlements` |
| Kompileringsflagga | – | `STAGING $(inherited)` |
| App-ikon | `AppIcon` | `AppIconStaging` |
| Namn på hemskärmen | Housebalance | Housebalance Staging |
| App Store Connect-app | Housebalance (6839777894) | Housebalance Staging (6839778243) |

Båda targets kompilerar samma mapp (`Transactions/`, target-membership i båda) med samma `Info.plist`. Det finns ingen kod att hålla i synk, bara byggställningar. En ny fil i `Transactions/` hamnar automatiskt i båda. Testtargeten och UI-testerna kör mot produktionstargeten.

## Vad `STAGING` ändrar i koden

- **CloudKit**: `CloudSyncEngine.containerIdentifier` väljer container med `#if STAGING`. Entitlements listar bara staging-containern. Det finns ingen fallback till produktionscontainern, varken i kod eller entitlements.
- **Felsökning** (`DEBUG || STAGING`): Inställningar → Felsökning (exempeldata, välkomstskärmen, hämta från iCloud) och startargumenten i `LaunchOptions` finns också i TestFlight-byggen av staging. `ExampleData` kompileras bara i dessa byggen.
- **Märkning**: en orange rad "Staging – testdata, inte den riktiga appen" överst i Inställningar. Versionen längst ner i Inställningar (`AppVersionInfo`) slutar med "· Staging", och med "· Debug" i Xcode-byggen.

`ProductionIdentityTests` låser produktionens container, bundle-ID och visningsnamn och kontrollerar att versionen saknar staging-märkning. Testerna kör i produktionsappen, så staging-grenarna kompileras aldrig där.

## Skydd i CI

`Transactions/ci_scripts/ci_pre_xcodebuild.sh` körs av Xcode Cloud före varje åtgärd i båda produkterna. Skriptet känner igen appen på workflowens schema (`CI_XCODE_SCHEME`), läser app-targetens Release-inställningar med `xcodebuild -showBuildSettings` och avbryter bygget om:

- **staging** (`Transactions Staging`) saknar sitt bundle-ID, `TransactionsStaging.entitlements` eller `STAGING`-flaggan, om staging-containern saknas i entitlements eller i `CloudSyncEngine.swift`, eller om entitlements listar produktionscontainern
- **produktion** (`Transactions`) har fel bundle-ID eller entitlements, kompileras med `STAGING`, saknar produktionscontainern i entitlements eller kod, eller om entitlements listar staging-containern

Andra scheman (`Transactions UI Tests`) hoppas över, liksom steget test-without-building i en teståtgärd. Det körs på en separat maskin utan projektet och bygger ingenting, och build-for-testing är redan kontrollerat. Kör kontrollen lokalt så här:

```sh
cd Transactions
CI_XCODE_SCHEME="Transactions Staging" CI_PROJECT_FILE_PATH="$PWD/Transactions.xcodeproj" sh ci_scripts/ci_pre_xcodebuild.sh
```

Containern i `CloudSyncEngine.swift` söks fortfarande som en exakt sträng ([ARKITEKTUR.md](ARKITEKTUR.md), 3.10). Flyttas den eller formateras den om, måste skriptet ändras samtidigt.

## Xcode Cloud

Varje app är en egen produkt i Xcode Cloud med ett eget delat schema. `ci_scripts/` ligger bredvid `Transactions.xcodeproj`, där Xcode Cloud letar efter skripten. Projektet använder Xcode 27-formatet (`project.xcproj`), så workflowerna måste bygga med Xcode 27 eller senare.

Produkterna och kopplingen till GitHub (`SubZane/transactions-ios-app`) skapas i Xcode, inte i repot. Xcode Cloud bygger från GitHub, så allt måste vara pushat först.

1. Öppna `Transactions/Transactions.xcodeproj`. Gå till Integrate → **Create Workflow…** och välj produkten **Transactions**. Xcode ber om åtkomst till GitHub-repot första gången. Godkänn i webbläsaren och installera Xcode Cloud-appen för repot. Välj sedan App Store Connect-appen **Housebalance**.
2. Gör samma sak för produkten **Transactions Staging** och välj appen **Housebalance Staging**. I Report navigator → Cloud syns nu två produkter.
3. Skapa workflowerna nedan, kör var och en manuellt en gång och kontrollera att loggen för `ci_pre_xcodebuild.sh` visar `Identity check passed for …`.

| Produkt | Workflow | Start | Åtgärder | Efteråt |
| --- | --- | --- | --- | --- |
| Transactions Staging | **Staging TestFlight** | Varje commit på grenen `testflight` | Archive, iOS, schema `Transactions Staging`, Deployment Preparation **TestFlight (Internal Testing Only)** | TestFlight Internal Testing, intern grupp i Housebalance Staging |
| Transactions | **Production** | Varje commit på grenen `main` | Test (iOS, schema `Transactions`, en iPhone-simulator) och Archive (iOS, schema `Transactions`, Deployment Preparation **TestFlight and App Store**) | TestFlight Internal Testing, intern grupp i Housebalance |

Ett staging-bygge skickas genom att flytta `testflight` framåt, till exempel `git push origin main:testflight`. Både `main` och `testflight` bygger alltså vid varje commit, men varje gren bara sin egen app.

- Välj aldrig schemat `Transactions` i en staging-workflow eller tvärtom. CI-skriptet kontrollerar att schemat bygger rätt identitet, inte att schemat hör till produkten. Ett fel schema stoppas först när TestFlight vägrar ta emot ett bundle-ID som tillhör en annan app.
- Xcode Cloud sätter byggnumret själv (`CI_BUILD_NUMBER`), räknat per produkt. Housebalance Staging har byggen 1–4 från fastlane, så produkten **Transactions Staging** måste börja på 5 eller högre: App Store Connect → Housebalance Staging → Xcode Cloud → Settings → Build Number. Det går inte att ställa in via API:t. Uppladdningar från fastlane skulle krocka med numren igen, så `staging_beta` och `beta` är borttagna och båda apparna släpps bara via workflowerna.
- Båda apparnas interna grupp, "Interna testare", har tillgång till alla byggen. Nya byggen når testarna utan efteråt-åtgärd i workflowen.
- Workflowerna är inställda via App Store Connect API:t (`ciWorkflows`): Xcode och macOS "Latest Release", ren byggmiljö, tester på iPhone 17-simulatorn i schemats testinställningar.
- UI-testerna (`Transactions UI Tests`) är långsamma. Lägg dem i en egen workflow med manuell start om de ska köras i molnet.

## Engångssteg hos Apple

1. ✅ App ID:n för båda bundle-ID:na, med iCloud (CloudKit) och Push. Registrerade av Xcodes automatiska signering.
2. ✅ iCloud-containrarna. Kontrollera under Apple Developer → Identifiers att varje App ID bara använder sin egen container. Om produktionscontainern också vore vald kunde ett staging-bygge signeras för riktig data.
3. ✅ Båda apparna i App Store Connect (`fastlane ios create_apps`, Apple ID och tvåstegskod).
4. ☐ CloudKit-schemat. Kör schemat `Transactions Staging` från Xcode (Debug) på en enhet inloggad i iCloud, så att posttyperna skapas i Development. Kontrollera dem i CloudKit Console (container `iCloud.com.lee-norman.transactions.staging`) och driftsätt sedan schemat till staging-containerns Production. TestFlight-byggen använder Production.

`fastlane ios check_setup` kontrollerar steg 1 och 3 med API-nyckeln. Containrarna går inte att läsa med nyckeln.

## Släppa till TestFlight

```sh
git push origin main:testflight
```

Pushen till grenen `testflight` startar workflowen **Staging TestFlight** ovan, som laddar upp till Housebalance Staging. Produktionsappen laddas upp på samma sätt av workflowen **Production** vid varje commit på `main`. Det finns inga fastlane-lanes som laddar upp, eftersom byggnumren då skulle krocka med Xcode Cloud. `fastlane ios staging_build` och `fastlane ios build` bygger bara en signerad `.ipa` i `build/`, utan uppladdning.

API-nyckeln ligger i `fastlane/app_store_connect_api_key.json` (git-ignorerad) eller pekas ut med `ASC_API_KEY_PATH`. Signeringen använder Apple-kontot som är inloggat i Xcode.

## Att tänka på

- `MARKETING_VERSION` höjs på båda app-targets samtidigt.
- En ny byggställning som skiljer sig mellan apparna (till exempel en ny capability) läggs till på båda targets, med staging-värdet på staging-targeten.
- Ny kod som pekar ut en identitet (container, bundle-ID, URL-schema, produkt-ID) väljer värde med `#if STAGING` utan fallback och får ett test i `ProductionIdentityTests`.
