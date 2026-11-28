import 'dart:typed_data';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/ai/aiProvider.dart';
import 'package:budget/struct/ai/claudeProvider.dart';
import 'package:budget/struct/ai/customProvider.dart';
import 'package:budget/struct/ai/geminiProvider.dart';
import 'package:budget/struct/ai/openAiProvider.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class AiManager {
  static final AiManager _instance = AiManager._internal();
  factory AiManager() => _instance;
  AiManager._internal();

  final Map<AiProviderType, BaseAiProvider> _providers = {
    AiProviderType.gemini: GeminiAiProvider(),
    AiProviderType.openAi: OpenAiProvider(),
    AiProviderType.claude: ClaudeProvider(),
    AiProviderType.custom: CustomAiProvider(),
  };
  final Map<AiProviderType, String> _cachedLiveDefaultModels = {};

  BaseAiProvider getProvider(AiProviderType type) {
    return _providers[type] ?? _providers[AiProviderType.gemini]!;
  }

  AiProviderType get activeProviderType {
    String? stored = appStateSettings["activeAiProvider"]?.toString();
    return getProviderTypeFromId(stored);
  }

  BaseAiProvider get activeProvider => getProvider(activeProviderType);

  bool get isAiEnabled => appStateSettings["geminiEnabled"] ?? true;

  String getActiveApiKey() {
    String keySetting = activeProviderType.keySettingName;
    return (appStateSettings[keySetting] ?? "").toString().trim();
  }

  String getActiveModel() {
    String modelSetting = activeProviderType.modelSettingName;
    String? stored = appStateSettings[modelSetting]?.toString().trim();
    if (stored == null || stored.isEmpty || stored.toLowerCase() == "default") {
      return _cachedLiveDefaultModels[activeProviderType] ??
          activeProviderType.defaultModel;
    }
    return stored;
  }

  Future<String> resolveActiveModel({
    AiProviderType? providerOverride,
    String? apiKeyOverride,
    String? customEndpointOverride,
  }) async {
    final AiProviderType type = providerOverride ?? activeProviderType;
    final String? stored = appStateSettings[type.modelSettingName]?.toString().trim();
    if (stored != null && stored.isNotEmpty && stored.toLowerCase() != "default") {
      return stored;
    }
    final String? cached = _cachedLiveDefaultModels[type];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }
    try {
      final provider = getProvider(type);
      final String key = (apiKeyOverride ??
              appStateSettings[type.keySettingName] ??
              "")
          .toString()
          .trim();
      final String? endpoint = customEndpointOverride ??
          appStateSettings["customAiEndpoint"]?.toString().trim();
      final result = await provider.fetchAvailableModels(
        apiKey: key,
        customEndpoint: endpoint,
      );
      if (result.fromApi && result.models.isNotEmpty) {
        final AiModelOption preferred = result.models.firstWhere(
          (m) => m.isDefault,
          orElse: () => result.models.first,
        );
        _cachedLiveDefaultModels[type] = preferred.key;
        return preferred.key;
      }
    } catch (_) {}
    return type.defaultModel;
  }

  bool isConfigured() {
    if (!isAiEnabled) return false;
    if (activeProviderType == AiProviderType.custom) {
      return (appStateSettings["customAiEndpoint"] ?? "").toString().trim().isNotEmpty;
    }
    return getActiveApiKey().isNotEmpty;
  }

  Future<AiConnectionTestResult> testActiveConnection({
    AiProviderType? providerOverride,
    String? apiKeyOverride,
    String? modelOverride,
    String? customEndpointOverride,
  }) async {
    AiProviderType type = providerOverride ?? activeProviderType;
    BaseAiProvider provider = getProvider(type);

    String key = apiKeyOverride ??
        (appStateSettings[type.keySettingName] ?? "").toString().trim();
    String model = modelOverride ??
        await resolveActiveModel(
          providerOverride: type,
          apiKeyOverride: key,
          customEndpointOverride: customEndpointOverride,
        );
    String? endpoint = customEndpointOverride ??
        appStateSettings["customAiEndpoint"]?.toString().trim();

    return await provider.testConnection(
      apiKey: key,
      model: model,
      customEndpoint: endpoint,
    );
  }

  Future<Map<String, String?>?> recommendCategory(
      String title, BuildContext context) async {
    if (!isConfigured()) return null;

    Map<String, List<String>> categoriesWithSubcategories =
        await _buildCategoryTree();

    final String resolvedModel = await resolveActiveModel();
    final raw = await activeProvider.recommendCategory(
      title: title,
      categoriesWithSubcategories: categoriesWithSubcategories,
      apiKey: getActiveApiKey(),
      model: resolvedModel,
      customEndpoint: appStateSettings["customAiEndpoint"]?.toString(),
    );
    if (raw == null) return null;
    return _validateCategoryPair(
      raw["category"],
      raw["subcategory"],
      categoriesWithSubcategories,
    );
  }

  Future<List<ParsedAiTransaction>?> parseTransactionText(
      String text, BuildContext context) async {
    if (!isConfigured()) return null;

    Map<String, List<String>> categoriesWithSubcategories =
        await _buildCategoryTree();
    List<String> wallets = _buildWalletsList(context);

    final String resolvedModel = await resolveActiveModel();
    final rawList = await activeProvider.parseTransactionText(
      text: text,
      categoriesWithSubcategories: categoriesWithSubcategories,
      walletNames: wallets,
      extraRules: appStateSettings["aiExtraRules"]?.toString(),
      referenceTime: DateTime.now(),
      apiKey: getActiveApiKey(),
      model: resolvedModel,
      customEndpoint: appStateSettings["customAiEndpoint"]?.toString(),
    );
    return _validateTransactions(rawList, categoriesWithSubcategories, wallets);
  }

  Future<List<ParsedAiTransaction>?> parseReceipt(
      Uint8List imageBytes, BuildContext context) async {
    if (!isConfigured()) return null;

    Map<String, List<String>> categoriesWithSubcategories =
        await _buildCategoryTree();
    List<String> wallets = _buildWalletsList(context);

    final String resolvedModel = await resolveActiveModel();
    final rawList = await activeProvider.parseReceiptImage(
      imageBytes: imageBytes,
      categoriesWithSubcategories: categoriesWithSubcategories,
      walletNames: wallets,
      apiKey: getActiveApiKey(),
      model: resolvedModel,
      customEndpoint: appStateSettings["customAiEndpoint"]?.toString(),
    );
    return _validateTransactions(rawList, categoriesWithSubcategories, wallets);
  }

  String? _cleanNullLike(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower == "null" || lower == "none" || lower == "n/a" || lower == "unknown") {
      return null;
    }
    return trimmed;
  }

  Map<String, String?> _validateCategoryPair(
    String? rawCategory,
    String? rawSubcategory,
    Map<String, List<String>> catalog,
  ) {
    if (catalog.isEmpty) {
      return {
        "category": _cleanNullLike(rawCategory),
        "subcategory": _cleanNullLike(rawSubcategory),
      };
    }

    final String? catCandidate = _cleanNullLike(rawCategory);
    final String? subCandidate = _cleanNullLike(rawSubcategory);

    String? matchedCategory;
    String? matchedSubcategory;

    if (catCandidate != null) {
      final catLower = catCandidate.toLowerCase();
      for (final mainName in catalog.keys) {
        if (mainName.toLowerCase() == catLower) {
          matchedCategory = mainName;
          break;
        }
      }
      // If LLM placed a subcategory name in the "category" field, resolve its parent
      if (matchedCategory == null) {
        for (final entry in catalog.entries) {
          for (final subName in entry.value) {
            if (subName.toLowerCase() == catLower) {
              matchedCategory = entry.key;
              matchedSubcategory = subName;
              break;
            }
          }
          if (matchedCategory != null) break;
        }
      }
    }

    if (matchedCategory != null && subCandidate != null) {
      final subLower = subCandidate.toLowerCase();
      final subs = catalog[matchedCategory] ?? const [];
      for (final subName in subs) {
        if (subName.toLowerCase() == subLower) {
          matchedSubcategory = subName;
          break;
        }
      }
    } else if (matchedCategory == null && subCandidate != null) {
      final subLower = subCandidate.toLowerCase();
      for (final entry in catalog.entries) {
        for (final subName in entry.value) {
          if (subName.toLowerCase() == subLower) {
            matchedCategory = entry.key;
            matchedSubcategory = subName;
            break;
          }
        }
        if (matchedCategory != null) break;
      }
    }

    return {
      "category": matchedCategory,
      "subcategory": matchedSubcategory,
    };
  }

  String? _validateWalletName(String? rawWallet, List<String> walletNames) {
    final cleaned = _cleanNullLike(rawWallet);
    if (cleaned == null || walletNames.isEmpty) return null;
    final lower = cleaned.toLowerCase();
    for (final w in walletNames) {
      if (w.toLowerCase() == lower) return w;
    }
    return null;
  }

  List<ParsedAiTransaction>? _validateTransactions(
    List<ParsedAiTransaction>? rawList,
    Map<String, List<String>> catalog,
    List<String> walletNames,
  ) {
    if (rawList == null) return null;
    return rawList.map((tx) {
      final catPair = _validateCategoryPair(
        tx.categoryName,
        tx.subCategoryName,
        catalog,
      );
      final double? safeAmount =
          (tx.amount != null && tx.amount!.isFinite && tx.amount! >= 0)
              ? tx.amount
              : null;
      return ParsedAiTransaction(
        title: _cleanNullLike(tx.title),
        amount: safeAmount,
        income: tx.income,
        categoryName: catPair["category"],
        subCategoryName: catPair["subcategory"],
        walletName: _validateWalletName(tx.walletName, walletNames),
        dateTime: tx.dateTime,
        note: _cleanNullLike(tx.note),
      );
    }).toList();
  }

  @visibleForTesting
  Map<String, String?> validateCategoryPairForTest(
    String? rawCategory,
    String? rawSubcategory,
    Map<String, List<String>> catalog,
  ) =>
      _validateCategoryPair(rawCategory, rawSubcategory, catalog);

  @visibleForTesting
  String? validateWalletNameForTest(
    String? rawWallet,
    List<String> walletNames,
  ) =>
      _validateWalletName(rawWallet, walletNames);

  @visibleForTesting
  List<ParsedAiTransaction>? validateTransactionsForTest(
    List<ParsedAiTransaction>? rawList,
    Map<String, List<String>> catalog,
    List<String> walletNames,
  ) =>
      _validateTransactions(rawList, catalog, walletNames);

  Future<String?> generateAnswer({
    required String prompt,
    String? systemInstruction,
  }) async {
    if (!isConfigured()) return null;

    final String resolvedModel = await resolveActiveModel();
    return await activeProvider.generateAnswer(
      prompt: prompt,
      systemInstruction: systemInstruction,
      apiKey: getActiveApiKey(),
      model: resolvedModel,
      customEndpoint: appStateSettings["customAiEndpoint"]?.toString(),
    );
  }

  Future<Map<String, List<String>>> _buildCategoryTree() async {
    Map<String, List<String>> result = {};
    if (appStateSettings["aiShareCategoryNames"] == false) return result;

    try {
      var allCats = await database.getAllCategories();
      for (var c in allCats) {
        if (c.mainCategoryPk == null) result[c.name] = [];
      }
      for (var c in allCats) {
        if (c.mainCategoryPk != null) {
          for (var main in allCats) {
            if (main.categoryPk == c.mainCategoryPk) {
              result[main.name]?.add(c.name);
              break;
            }
          }
        }
      }
    } catch (_) {}
    return result;
  }

  List<String> _buildWalletsList(BuildContext context) {
    if (appStateSettings["aiShareAccountNames"] == false) return [];
    try {
      return Provider.of<AllWallets>(context, listen: false)
          .list
          .map((w) => w.name)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

final aiManager = AiManager();
