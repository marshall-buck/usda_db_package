# Changelog

## 2.0.4

- The 51 individual fatty acids in
  `UsdaNutrientModel.originalNutrientTableEdit` now carry their common name
  after the USDA one, for example `16:0 (Palmitic acid)` instead of `16:0`.
  Ids, units and amounts are unchanged. Code that matches on these names
  should match on the nutrient id instead.
- The bundled foods data is minified, from 11.8 MB to 5.7 MB. Its content is
  unchanged.

## 2.0.3

- The bundled foods data is regenerated with `usda_db_creation` 2.1.0 and now
  carries every nutrient in `UsdaNutrientModel.originalNutrientTableEdit`:
  148 distinct nutrients, up from 93, and up to 122 per food, up from 81. The
  new ids are mostly individual fatty acids and sterols. The record format is
  unchanged.

## 2.0.2

- `UsdaDb.init` called while another `init` is running joins it and
  completes with it, instead of starting a second load over the first. The
  joining call's `fileLoader` is not used.
- Fixed `UsdaDb.isInitializing` reading false while an overlapping `init` was
  still running.

## 2.0.1

- Fixed `UsdaDb.isDataLoaded` reading true while `init()` was still filling
  the tables, which let a query made during `init()` answer from an empty
  table instead of throwing. Both tables are now filled first and set
  together.
- A second `init()` keeps answering from the tables already loaded until the
  new ones are ready, instead of from empty ones.

## 2.0.0

- **BREAKING:** `UsdaFoodModel` has a new required `categoryCode` parameter.
  Code that constructs a `UsdaFoodModel` directly must pass it.
- **BREAKING:** `categoryCode` is part of `UsdaFoodModel` equality.
- **BREAKING:** the foods asset now uses the single character keys written by
  `usda_db_creation` 2.0: `d` for the description, `c` for the category code
  and `n` for the nutrients. A foods JSON supplied through a custom
  `FileService` must use the new keys.
- `UsdaFoodModel.categoryCode` holds the food's USDA category code, for
  example `1800`.
- `UsdaFoodModel.category` returns the code as a `UsdaFoodCategoryModel`
  carrying its display name, for example `Baked Products`.
- New `UsdaFoodCategoryModel` with `code`, `name`, `isKnown`, `fromCode`,
  `nameFor` and the static `foodCategories` table of all 28 USDA categories.
- `UsdaDb.queryFoods` takes an optional `categoryCode` that keeps only foods in
  that category.
- `UsdaDb.queryFoodsByCategory` returns every food in a category.
- `UsdaDb.categories` lists the categories the loaded foods belong to, in code
  order.

## 1.1.0

- `UsdaFoodModel.matchedWords` lists the words in a food's description that
  matched the search it was returned for, in their original case.
- `UsdaFoodModel.matchTerms` holds the sanitized terms behind
  `matchedWords`. It is not part of equality.
- `UsdaFoodModel.withMatchTerms()` copies a food with new match terms.
- `UsdaDb.queryFoods` sets the match terms on every food it returns, keeping
  only the search words the index matched.
- `UsdaDb.queryFood` takes an optional `matchWordsFor` to fill `matchedWords`.
  It does not affect which food is returned.

## 1.0.0

- Initial release.
