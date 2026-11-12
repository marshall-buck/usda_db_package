import 'dart:async';
import 'dart:developer' as dev;

import 'package:usda_db_package/src/autocomplete_data.dart';
import 'package:usda_db_package/src/exceptions.dart';
import 'package:usda_db_package/src/extensions/string_ext.dart';
import 'package:usda_db_package/src/file_service.dart';
import 'package:usda_db_package/src/foods_data.dart';
import 'package:usda_db_package/src/initializer.dart';
import 'package:usda_db_package/src/models/models.dart';

/// Read-only access to the packaged USDA SR Legacy database.
///
/// Construct one, [init] it, then query it. [init] reads and parses both data
/// assets - a few hundred milliseconds of work, off the UI isolate - and
/// throws a [UsdaDbException] if either fails. Query before that, or after
/// [dispose], and it throws the same.
///
/// ```dart
/// final db = UsdaDb();
/// await db.init();
///
/// final food = await db.queryFood(id: 167512);
/// final foods = await db.queryFoods(searchString: 'apple');
///
/// db.dispose();
/// ```
///
/// [init] takes an optional [FileService], which is how a test supplies data
/// without going through the asset bundle; the default reads the packaged
/// files.
class UsdaDb {
  /// Creates an empty database. Call [init] before querying it.
  UsdaDb();

  /// Assigned on every [init] call so a failed initialization can be retried.
  FileService _fileLoader = FileService();
  AutoCompleteData? _autoCompleteData;
  FoodsData? _foodsData;

  /// The [init] in flight, or null when none is.
  Future<void>? _initializing;

  /// Whether both data tables are filled and the db can be queried.
  ///
  /// False for the whole of a first [init], since neither table is set until
  /// both are filled.
  bool get isDataLoaded => _autoCompleteData != null && _foodsData != null;

  /// Returns true while [init] is running.
  bool get isInitializing => _initializing != null;

  /// Loads and parses both data files. Await this before querying.
  ///
  /// Any failure arrives as a [UsdaDbException] carrying the underlying error and
  /// its stack trace. Nothing is left half loaded: a failed call can simply be
  /// awaited again.
  ///
  /// A call made while another is running joins it and completes with it,
  /// rather than starting a second load over the first; its [fileLoader] is
  /// not used.
  Future<void> init({FileService? fileLoader}) =>
      _initializing ??= _init(fileLoader ?? FileService())
          .whenComplete(() => _initializing = null);

  /// Loads both data files through [fileLoader].
  Future<void> _init(FileService fileLoader) async {
    _fileLoader = fileLoader;
    try {
      await _loadData();
    } catch (e, st) {
      throw UsdaDbException(e.toString(), st);
    }
  }

  /// Fills both tables, then sets them together, so no query ever reads a
  /// table that is still filling, and a later [init] answers from the tables
  /// already set until the new ones are ready.
  ///
  /// Where either fails, drops every table, those an earlier [init] set
  /// included, so a failed call leaves the db unloaded.
  Future<void> _loadData() async {
    try {
      final autoCompleteData = AutoCompleteData();
      final foodsData = FoodsData();
      await Future.wait(
        [
          _fill(autoCompleteData, FileService.fileNameAutocompleteData),
          _fill(foodsData, FileService.fileNameFoods),
        ],
        eagerError: true,
      );
      _autoCompleteData = autoCompleteData;
      _foodsData = foodsData;
      dev.log('init() completed ', name: 'DB');
    } catch (e) {
      dispose();
      rethrow;
    }
  }

  /// Drops both data tables. [init] can be called again afterwards.
  void dispose() {
    _foodsData?.clear();
    _autoCompleteData?.clear();
    _foodsData = null;
    _autoCompleteData = null;

    dev.log('dispose completed', name: 'DB');
  }

  /// Throws a [UsdaDbException] unless [init] has completed successfully.
  void _requireDataLoaded() {
    if (!isDataLoaded) {
      throw UsdaDbException('The DB has not been initialized properly!');
    }
  }

  /// The food with the USDA [id], or `null` if the database has no such food.
  ///
  /// [id] alone decides which food is returned. [matchWordsFor] only fills the
  /// food's [UsdaFoodModel.matchedWords] with the description words containing
  /// any of its words; the food is returned whether or not any match.
  Future<UsdaFoodModel?> queryFood({
    required int id,
    String? matchWordsFor,
  }) async {
    _requireDataLoaded();
    final food = _foodsData!.queryFood(id);
    if (food == null || matchWordsFor == null) return food;
    return food.withMatchTerms(
      List.unmodifiable(matchWordsFor.sanitizeSentence()),
    );
  }

  /// The foods matching [searchString], empty if none do.
  ///
  /// [searchString] is split on whitespace and punctuation. With [all] set, a
  /// food has to match every word; with it clear, any one word is enough.
  ///
  /// An id the autocomplete index reports but the foods table does not hold is
  /// a data-integrity failure; it is logged and dropped rather than handed back
  /// to the caller as a `null` to trip over.
  ///
  /// Each food's [UsdaFoodModel.matchedWords] lists the description words that
  /// matched.
  ///
  /// With [categoryCode] set, only foods in that category are returned. An
  /// unknown code returns an empty list.
  Future<List<UsdaFoodModel>> queryFoods({
    required String searchString,
    bool all = true,
    int? categoryCode,
  }) async {
    _requireDataLoaded();
    final sanitizedWords =
        List<String>.unmodifiable(searchString.sanitizeSentence());
    if (sanitizedWords.isEmpty) return [];

    final ids = all ? _getIdsAll(sanitizedWords) : _getIdsAny(sanitizedWords);

    if (ids.isEmpty) return [];

    // With `all` clear a food may be returned for some words and not others;
    // only words the index knows can have caused a match.
    final matchedTerms = all
        ? sanitizedWords
        : List<String>.unmodifiable(
            sanitizedWords.where(
              (term) =>
                  _autoCompleteData!.getFoodIndexes(substring: term).isNotEmpty,
            ),
          );

    final foodsData = _foodsData!;
    final foods = <UsdaFoodModel>[];
    for (final id in ids) {
      final food = foodsData.queryFood(id);
      if (food == null) {
        dev.log(
          'Autocomplete index references food id $id, '
          'which is missing from the foods table.',
          name: 'UsdaDb Package: UsdaDb.queryFoods()',
          error: 'Dangling food id $id',
        );
        continue;
      }
      if (categoryCode != null && food.categoryCode != categoryCode) continue;
      foods.add(food.withMatchTerms(matchedTerms));
    }
    return foods;
  }

  /// Every food in the category with [categoryCode], empty if none are.
  ///
  /// Foods come back in database order, with no [UsdaFoodModel.matchedWords].
  /// An unknown code returns an empty list.
  Future<List<UsdaFoodModel>> queryFoodsByCategory({
    required int categoryCode,
  }) async {
    _requireDataLoaded();
    return _foodsData!.queryFoodsByCategory(categoryCode);
  }

  /// The categories the loaded foods belong to, in ascending code order.
  ///
  /// Only categories with at least one food are listed, so each one is a
  /// filter for [queryFoods] or [queryFoodsByCategory] that can return
  /// results. That is fewer than the full
  /// [UsdaFoodCategoryModel.foodCategories] table.
  ///
  /// Throws a [UsdaDbException] unless [init] has completed successfully.
  List<UsdaFoodCategoryModel> get categories {
    _requireDataLoaded();
    return [
      for (final code in _foodsData!.categoryCodes)
        UsdaFoodCategoryModel.fromCode(code),
    ];
  }

  /// Food ids whose description contains every word in [sanitizedWords].
  Set<int> _getIdsAll(List<String> sanitizedWords) {
    if (sanitizedWords.isEmpty) {
      return {};
    }

    var ids =
        _autoCompleteData!.getFoodIndexes(substring: sanitizedWords[0]).toSet();

    if (sanitizedWords.length == 1) {
      return ids;
    }
    for (var i = 1; i < sanitizedWords.length; i++) {
      final term = sanitizedWords[i];
      final setTerm =
          _autoCompleteData!.getFoodIndexes(substring: term).toSet();
      ids = ids.intersection(setTerm);

      if (ids.isEmpty) {
        break;
      }
    }

    return ids;
  }

  /// Food ids whose description contains any word in [sanitizedWords].
  Set<int> _getIdsAny(List<String> sanitizedWords) {
    final ids = <int>{};
    for (final term in sanitizedWords) {
      ids.addAll(_autoCompleteData!.getFoodIndexes(substring: term));
    }
    return ids;
  }

  /// Fills [table] from the data file [fileName].
  Future<void> _fill(DataInitializer table, String fileName) async {
    final jsonString = await _fileLoader.loadData(fileName: fileName);
    await table.init(jsonString: jsonString);
  }

  @override
  String toString() => isDataLoaded
      ? 'UsdaDb: ${_foodsData!.foodsList.length} foods from the USDA '
          'SR Legacy database, ready to search.'
      : 'UsdaDb: not initialized.';
}
