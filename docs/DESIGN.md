# Designriktning

Inspiration och koncept, ingen exakt design. Bilden visar känslan vi siktar på. Skärmarna anpassas efter vad appen faktiskt gör (se [PLAN.md](PLAN.md), kapitel 7).

![Designkoncept](design/koncept.png)

Senast uppdaterad: 2026-11-26

---

## 1. Känsla

- **Lugn, trygg, "bank".** Djupgrön som bärande färg, mycket luft och ljusa kort på varm sandbakgrund.
- **En stor siffra i fokus.** Varje huvudskärm har *en* viktig siffra högst upp i den gröna headern (i konceptet saldot "4056.56 $", hos oss skillnaden mellan er).
- **Mjuka former:** rundade kort, kapselformade staplar och pill-knappar, och en mjuk våg där den gröna headern möter innehållet.
- **Tydlig hierarki i listor:** rubrik i fetstil, datum litet och grått under, belopp högerställt och fett.

## 2. Designtokens (utgångsvärden)

Färgerna är uppmätta ungefärligt ur konceptbilden och justeras när de provas i appen. De ska ligga i `DesignSystem/Theme`, med varianter för mörkt läge.

| Token | Ljust | Användning |
| --- | --- | --- |
| `brand` | `#178A51` | Primär grön: header (överkant), valda tillstånd, knappar, aktiv flik |
| `brandDeep` | `#1A462B` | Headerns gradient (nederkant), vågform |
| `brandChart` | `#146238` | Staplar och ringar i diagram |
| `background` | sand `#F4EEE4` (mörkt: `#1C1A17`) | Skärmbakgrund under headern, i formulär och listor (`warmGroupedBackground()`) |
| `surface` | varmvitt `#FFFCF7` (mörkt: `#2A2723`) | Kort, listrader och formulärrader (`warmRows()`) |
| `wheat` | vetebeige `#E9D7AE` (mörkt: `#D8C397`) | Kontroller på den mörkgröna raden: aktivt filter, vald dag. Mörkgrön text/ikon. |
| `track` | beige `#EAE2D5` (mörkt: `#3A3631`) | Sökfält, diagrammens bakgrundsspår, avdelare |
| `textPrimary` | systemets `.primary` | Rubriker, belopp |
| `textSecondary` | systemets `.secondary` | Datum, hjälptext |
| `expense` / `withdrawal` | grön / röd (systemets) | Beloppsfärg i listan, med tecken: utgift `+1 254 kr` (räknas till din fördel), uttag `−2 000 kr` |
| `memberA` / `memberB` | amber `#f2a600` / aqua `#00b894` (mörkt: `#d28e05` / `#00a888`) | Personfärger i stapel, kort och diagram. Webbappens `#FBBF24`/`#2DD4BF` var för ljusa för diagram och byttes (validerat med dataviz-metoden 2026-11-26). |

- **Varm ton** (beslut 2026-11-27): sand och varmvitt i stället för konceptets kalla grå, även i mörkt läge (varm nästan-svart och varm mörkgrå). Personfärgerna är validerade mot de varma ytorna.
- **Mörkt läge:** headern behåller den gröna gradienten.
- **Typografi:** systemtypsnittet (SF Pro) med Dynamic Type. Stora siffror i `.largeTitle`/`.system(size:weight: .bold, design: .rounded)` med `monospacedDigit()` så att de inte hoppar när de ändras.
- **Hörnradie:** kort 16, listrader i kort 12, pill-knappar kapsel. Ikoner i listor ligger i en rundad ruta på 32×32.
- **Spacing:** 4-punktsskala (4, 8, 12, 16, 24, 32).

## 3. Från koncept till våra skärmar

| Konceptskärm | Hos oss | Anpassning |
| --- | --- | --- |
| **Login** (grön helskärm) | **Välkommen / Gå med i hushåll** | Inget lösenord, för iCloud sköter identiteten. Grön helskärm med logotyp, kort förklaring, namnfält och en vetebeige pilknapp ("Kom igång"). Att gå med i ett hushåll är ett formulär med namn och "Gå med". |
| **Home** (saldo + Last transactions) | **Översikt** | Den stora siffran är *skillnaden* ("1 250 kr") med text under ("Andreas ligger före" / "Ni är jämna"). I den fästa raden: `BalanceBar`, en delad stapel i de två personernas färger med varsin procentsats. Målet är 50/50 (beslut 2026-12-07, ersätter dragkampsstapeln). Med två positiva netton är andelen nettot delat med summan. Den räknas från samma utslag som tidigare (`tilt`), så ett negativt netto ger en låg andel i stället för att vända på andelarna. En del som är för smal för sin siffra visar bara färgen. Siffran är mörkgrön (`brandDeep`) på amber och vit på aqua (`Theme.Colors.onMember`), eftersom vitt på amber är svårläst. |
| **Cards** (kortkarusell + lista) | **Personkort** överst i Översikt eller i Mina | Karusell med ett kort per person (`memberA`/`memberB`-färg) som visar netto, utgifter och uttag. Sidindikator med prickar. Webbappens två `UserBalanceCard` blir alltså svepbara kort. "Delete"-pillen används inte; borttagning sker i editorn ("Ta bort transaktionen") eller i radens kontextmeny. Svep för att ta bort finns inte. |
| **Statistics** (staplar + ringar) | **Statistik** | Swift Charts: grupperade staplar per månad och person, och liggande staplar per kategori i stället för ringar (lättare att jämföra storlekar). Nyckeltal överst som i konceptet. |
| **Search** (dagremsa + kortlista) | Sök via `.searchable` och dagremsa i **Mina** | Veckoremsan med vald dag i grön ruta används som snabbfilter per dag/vecka i transaktionslistan. Ingen egen sökflik: sök ligger i listan. |

### Listrad (transaktion)

```text
┌──────────────────────────────────────────────┐
│ [🛒]  Groceries · ICA Maxi            −254 kr │
│       12 nov · Andreas                        │
└──────────────────────────────────────────────┘
```

- Ikon: kategorins SF Symbol i en rundad ruta tonad i kategorifärgen. Uttag får en egen symbol (t.ex. `banknote`).
- Rad 1: kategori + beskrivning. Rad 2: datum och person (prick i personens färg).
- Belopp högerställt, fetstil, med `expense`/`withdrawal`-färg.

### Flikar

Konceptet har en platt flikrad med grön markering. På iOS 26+ använder vi **systemets `TabView`** (Liquid Glass) med `brand` som tint, istället för en egenbyggd flikrad. Den ser rätt ut med systemet, får tillgänglighet gratis och följer framtida iOS-ändringar. Flikar: **Översikt · Mina · Statistik · Inställningar**. "Lägg till" är en `+` uppe till höger i navigeringsfältet på Översikt och Mina, som i Påminnelser och Kontakter.

### Header med våg

- Grön gradient (`brand` → `brandDeep`, helt mörkgrön längst ner) bakom headern, som sträcker sig in under statusraden.
- Under headern ligger den **fästa raden** (stapeln eller dagremsan, sök och Filter) i `brandDeep`, med vågen som nederkant. Headern går sömlöst över i raden, och raden fäster sig under navigeringsfältet. **`+` i navigeringsfältet är det enda sättet att lägga till**: systemets glasknapp, utan titel och utan bakgrund på fältet, så att det gröna syns igenom. Plus ligger inte i raden, eftersom sök och filter ändrar vad listan visar medan plus skapar något nytt. Sök och Filter är halvgenomskinligt glas; Filter blir vetebeige när ett filter är aktivt.
- Översikt och Mina har inget navigationsfält, så raden fastnar dikt an mot statusraden när man scrollar (som webbappens sticky-sektion). Raden sträcker sig upp under statusraden när den sitter fast. Kontrollerna är vita på det gröna.
- Listan har egen sandbakgrund; grönt syns bara när man drar ner förbi toppen.
## 4. Principer

- **Systemkomponenter först**: `List`, `Form`, `TabView`, `.searchable`, `.sheet`, `DatePicker`. Egna komponenter bara där konceptet tillför något: header, personkort, listrad och diagram.
- **Tillgänglighet:** belopp läses upp med typ ("Utgift, Livsmedel, 254 kr"). Färg är aldrig enda bäraren av information: utgift har `+`, uttag `−` och en egen ikon. Kontrasten mellan vit text och `brand` ska klara WCAG AA (mät med verkliga värden).
- **Komponenter att bygga** (`DesignSystem/`): `BrandHeader`, `WaveShape`, `MemberBalanceCard`, `BalanceBar` med `SplitBar`, `TransactionRow`, `CategoryIcon`, `DayStrip`, `SectionHeader` (titel + åtgärd till höger, som "Filter" och "2/3").
- Alla komponenter får `#Preview` i ljust och mörkt läge, och med stor textstorlek.
