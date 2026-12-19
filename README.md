# usda_db_package

An offline copy of the USDA SR Legacy food database for Flutter apps: 7,006
foods with their category and nutrient amounts, plus a substring index for
autocomplete search. The data ships inside the package as Flutter assets, so
there is no network call, no API key and nothing for the consuming app to
declare.

Flutter only — see [Requirements](#requirements).

## Install

```yaml
dependencies:
  usda_db_package:
    git:
      url: https://github.com/marshall-buck/usda_db_package.git
```

```dart
import 'package:usda_db_package/usda_db_package.dart';
```

## Quick start

```dart
final db = UsdaDb();
await db.init();

final food = await db.queryFood(id: 167512);
// Pillsbury Golden Layer Buttermilk Biscuits, Artificial Flavor, refrigerated dough

final foods = await db.queryFoods(searchString: 'cheddar cheese'); // 14 foods

db.dispose();
```

`init()` reads and parses both data files and must complete before any query.
It does that work on a background isolate, so it does not block the frame; it
still takes a few hundred milliseconds, so call it once at startup rather than
per screen. A failed `init()` leaves nothing half loaded and can simply be
awaited again.

`isDataLoaded` stays false until both tables are filled, so a query made while
the first `init()` runs throws rather than answering from an empty table. A
later `init()` keeps answering from the tables already loaded until the new
ones are ready.

## UsdaDb

| Member | Returns | Notes |
| --- | --- | --- |
| `init({FileService? fileLoader})` | `Future<void>` | Loads both data files. Throws `UsdaDbException` on failure. A call made while one is running joins it. |
| `queryFood({required int id, String? matchWordsFor})` | `Future<UsdaFoodModel?>` | `null` if no food has that id. `matchWordsFor` fills `matchedWords`. |
| `queryFoods({required String searchString, bool all = true, int? categoryCode})` | `Future<List<UsdaFoodModel>>` | Empty if nothing matches. `categoryCode` keeps only foods in that category. |
| `queryFoodsByCategory({required int categoryCode})` | `Future<List<UsdaFoodModel>>` | Every food in the category. Empty for an unknown code. |
| `categories` | `List<UsdaFoodCategoryModel>` | The categories in the loaded data, in code order. |
| `isDataLoaded` | `bool` | True between a successful `init()` and `dispose()`. False for the whole of a first `init()`, and after a failed one. |
| `isInitializing` | `bool` | True while `init()` is running. Per instance. |
| `dispose()` | `void` | Drops both tables. `init()` can be called again afterwards. |

Querying before `init()` or after `dispose()` throws `UsdaDbException`.

## Searching

`queryFoods` matches **substrings of the food description**, not whole words.
The search string is lowercased, stripped of punctuation other than `%`, then
split on spaces and on `-`, `/`, `(`, `)`. Each resulting word must be at least
two characters; shorter ones match nothing.

- `all: true` (default) — a food must contain **every** word.
- `all: false` — a food need contain **any** one word.

```dart
await db.queryFoods(searchString: 'kale');               // 6
await db.queryFoods(searchString: 'kale raw');           // 1  - contains both
await db.queryFoods(searchString: 'kale raw', all: false); // 1,425 - either
```

Because matching is by substring, `utter` finds the 155 foods with
`buttermilk`, `butter` and so on in their description. The index holds 22,529
substrings, 2 to 15 characters long.

### Matched words

Every food `queryFoods` returns knows which words in its description matched,
for example to highlight them:

```dart
final foods = await db.queryFoods(searchString: 'utter');
foods.first.matchedWords; // ['Buttermilk']
```

A word matches when it contains any search word. Words keep their original
case, are split on spaces, `-`, `/`, `(` and `)`, and lose other punctuation.
Each appears once, in description order.

`queryFood` still looks up by id only, but given `matchWordsFor` it fills
`matchedWords` the same way. The food is returned whether or not anything
matches; without `matchWordsFor`, `matchedWords` is empty.

```dart
final food = await db.queryFood(id: 167512, matchWordsFor: 'dough');
food?.matchedWords; // ['dough']
```

`matchedWords` is worked out on each access, so a search costs nothing extra
until it is read. Hoist it into a variable if you read it more than once. The
terms behind it are in `matchTerms`, which is not part of equality: the same
food with different terms is still `==`.

## Foods, categories and nutrients

`UsdaFoodModel` carries `id`, `description`, `categoryCode`, `matchedWords`
(see [Matched words](#matched-words)), and `nutrients` — a
`Map<int, double>` of USDA nutrient id to amount **per 100 g of the food**:

```dart
food.nutrients[1008]; // 307.0
```

For amounts with their names and units, use `nutrientList` or `nutrient()`,
which return `UsdaNutrientModel`s:

```dart
for (final nutrient in food.nutrientList) {
  print('${nutrient.name}: ${nutrient.amount}${nutrient.unit}');
}
// Protein: 5.88g
// Ash: 3.5g
// Fiber, total dietary: 1.2g
// ...

food.nutrient(1008); // Calories: 307.0kcal
food.nutrient(9999); // null - this food has no such nutrient
```

`nutrientList` keeps the order the nutrients appear in `nutrients` and builds a
new list on every access — hoist it into a variable if you read it more than
once, for example inside a `build` method.

Names and units come from `UsdaNutrientModel.originalNutrientTableEdit`, keyed
by USDA nutrient id, also reachable directly:

```dart
UsdaNutrientModel.nameFor(1008); // 'Calories'
UsdaNutrientModel.unitFor(1008); // 'kcal'
```

Every nutrient id in the shipped data is in that table.

Individual fatty acids are named by their USDA shorthand, carbon atoms then
double bonds, with the common name in parentheses:

```dart
UsdaNutrientModel.nameFor(1265); // '16:0 (Palmitic acid)'
UsdaNutrientModel.nameFor(1272); // '22:6 n-3 (Docosahexaenoic acid, DHA)'
```

Some of them overlap: `18:1` is a total that includes `18:1 c` and `18:1 t`, so
adding every fatty acid together counts some fat twice.

### Categories

`categoryCode` is the food's USDA category code. For the code with its name,
use `category`, which returns a `UsdaFoodCategoryModel`:

```dart
food.categoryCode;  // 1800
food.category.name; // 'Baked Products'
```

Names come from `UsdaFoodCategoryModel.foodCategories`, keyed by USDA category
code, also reachable directly:

```dart
UsdaFoodCategoryModel.nameFor(1800); // 'Baked Products'
```

The table holds all 28 USDA categories. Every category code in the shipped
data is in it. An unknown code gives an empty `name` and `isKnown` false.

`UsdaDb.categories` lists only the 22 categories the shipped foods use, in
code order, ready for a filter menu. Pass a code to `queryFoods` to narrow a
search, or to `queryFoodsByCategory` to browse a whole category:

```dart
db.categories.first; // Dairy and Egg Products

await db.queryFoods(searchString: 'cheese', categoryCode: 100);
await db.queryFoodsByCategory(categoryCode: 1800);
```

## Errors

| Exception | When |
| --- | --- |
| `UsdaDbException` | `init()` failed, or a query ran before `init()` / after `dispose()`. |
| `UsdaDbFileException` | A data asset could not be read. |
| `UsdaDbFormatException` | A data asset was read but could not be decoded. |

`init()` wraps any failure in `UsdaDbException`, with the underlying
`UsdaDbFileException` or `UsdaDbFormatException` in its message and the
original stack trace in `stackTrace`. Catching `UsdaDbException` around
`init()` is enough.

A `UsdaDbFileException` from `init()` means the asset bundle does not hold the
data files — most often because the hash in `file_manifest.txt` no longer
matches the file names in `lib/data/`.

## What's in the database

- 7,006 foods, USDA SR Legacy.
- 148 distinct nutrients across the set; 1 to 122 per food. Calories (1008) is
  present for every food except 5 whose calories are zero.
- 22 of the 28 USDA food categories, one per food.
- All amounts are per 100 g.
- Two assets, `<hash>_foods_db.json` and `<hash>_autocomplete_hash.json`, plus
  `file_manifest.txt`, which holds the hash their names are prefixed with. About
  9 MB in all.

`init()` parses both files into in-memory maps, which stay resident for the
life of the instance so queries never touch the filesystem. The JSON strings
they were read from are dropped once parsing finishes; `dispose()` drops the
maps as well.

The files are generated by a separate package,
<https://github.com/marshall-buck/usda_db_creation>.

## Requirements

- Dart SDK ^3.1.0, and Flutter — the package cannot be used from pure Dart.

Two Flutter APIs are load-bearing. `rootBundle` reads the data out of the
consuming app's asset bundle, which is what lets the package ship its own data;
a pure Dart package cannot declare assets. `compute` moves parsing to a
background isolate. On web, where isolates do not exist, `compute` runs inline —
`init()` works, but it blocks while parsing.

## Testing against the package

`init` takes an optional `FileService`, which is how a test supplies its own
data instead of reading the bundle. App code should never pass one — the
default reads the packaged assets, and `FileService` is exported only so that
parameter's type can be named from outside the package.

```dart
class MockFileService extends Mock implements FileService {}

when(() => loader.loadData(fileName: FileService.fileNameFoods))
    .thenAnswer((_) async => myFoodsJson);

await db.init(fileLoader: loader);
```
