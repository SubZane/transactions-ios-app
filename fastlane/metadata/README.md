# App Store listing

One folder per App Store Connect locale, one file per field (the layout fastlane's deliver uses). Upload with
`fastlane ios store_metadata` (all locales) or `fastlane ios store_metadata locales:sv`. Limits: name and subtitle 30
characters, keywords 100, promotional text 170, description 4000. The URLs point at ../housebalance-web; Swedish pages
carry `?lang=sv`.

- `sv` is the primary locale and is live in App Store Connect.
- `en-US` is called "Fairly Divided" (subtitle "Keep shared costs even"): "Housebalance" was taken by another
  developer in the English store. The Swedish listing keeps the name Housebalance.
