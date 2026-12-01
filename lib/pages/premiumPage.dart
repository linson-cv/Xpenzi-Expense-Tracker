import 'dart:async';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/animatedExpanded.dart';
import 'package:budget/widgets/breathingAnimation.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/statusBox.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:budget/widgets/viewAllTransactionsButton.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sa3_liquid/sa3_liquid.dart';
import 'package:budget/widgets/openContainerNavigation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

bool premiumPopupEnabled = false;
bool tryStoreEnabled = kIsWeb == false && kDebugMode == false;
StreamSubscription<List<PurchaseDetails>>? purchaseListener;
Map<String, ProductDetails> storeProducts = {};
Map<String, String> productIDs = {
  'yearly': getPlatform(ignoreEmulation: true) == PlatformOS.isIOS
      ? 'xpenzi.pro.yearly' //iOS
      : 'xpenzi.pro.yearly', //Android
  'monthly': getPlatform(ignoreEmulation: true) == PlatformOS.isIOS
      ? 'xpenzi.pro.monthly' //iOS
      : 'xpenzi.pro.monthly', //Android
  'lifetime': getPlatform(ignoreEmulation: true) == PlatformOS.isIOS
      ? 'xpenzi.pro.life' //iOS
      : 'xpenzi.pro.lifetime', //Android
};

// A user has paid is appStateSettings["purchaseID"] is not null

class PremiumPage extends StatelessWidget {
  const PremiumPage({
    this.canDismiss = false,
    required this.popRouteWithPurchase,
    super.key,
  });
  final bool canDismiss;
  final bool popRouteWithPurchase;

  @override
  Widget build(BuildContext context) {
    Widget premiumPageWidget = Stack(
      children: [
        const PremiumBackground(),
        PageFramework(
          enableHeader: false,
          dragDownToDismiss: canDismiss,
          bottomPadding: false,
          backgroundColor: Colors.transparent,
          transparentAppBar: true,
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 20, vertical: 30),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            children: [
                              SizedBox(
                                height: MediaQuery.viewPaddingOf(context).top +
                                    MediaQuery.sizeOf(context).height * 0.1,
                              ),
                              Column(
                                children: [
                                  const XpenziProBanner(large: true),
                                  const SizedBox(height: 4),
                                  TextFont(
                                    text: "${"budget-like-a-pro".tr()} $globalAppName Pro",
                                    fontSize: 16,
                                    textColor: Colors.black,
                                    maxLines: 3,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                              SizedBox(
                                  height: 15 +
                                      MediaQuery.sizeOf(context).height *
                                          0.028),
                              Padding(
                                padding: const EdgeInsetsDirectional.symmetric(
                                    horizontal: 8.0),
                                child: IntrinsicWidth(
                                  child: Column(
                                    children: [
                                      SubscriptionFeature(
                                        iconData:
                                            appStateSettings["outlinedIcons"]
                                                ? Icons.category_outlined
                                                : Icons.category_rounded,
                                        label: "Pro Icon Packs & Shapes",
                                        description:
                                            "Unlock all premium category icon packs and custom shapes.",
                                      ),
                                      SubscriptionFeature(
                                        iconData:
                                            appStateSettings["outlinedIcons"]
                                                ? Icons.battery_saver_outlined
                                                : Icons.battery_saver_rounded,
                                        label: "Battery-Optimized Auto-Reader",
                                        description:
                                            "Capture bank & UPI alerts with zero background drain (Real-Time Reader stays free).",
                                      ),
                                      SubscriptionFeature(
                                        iconData:
                                            appStateSettings["outlinedIcons"]
                                                ? Icons.account_balance_wallet_outlined
                                                : Icons.account_balance_wallet_rounded,
                                        label: "Unlimited Accounts",
                                        description:
                                            "Track unlimited bank, card, UPI, and cash wallets.",
                                      ),
                                      SubscriptionFeature(
                                        iconData:
                                            appStateSettings["outlinedIcons"]
                                                ? Icons.cloud_done_outlined
                                                : Icons.cloud_done_rounded,
                                        label: "Unlimited Cloud Backups & Sync",
                                        description:
                                            "Unlimited Drive backup history & instant sync (1 daily backup stays free).",
                                      ),
                                      SubscriptionFeature(
                                        iconData:
                                            appStateSettings["outlinedIcons"]
                                                ? Icons.color_lens_outlined
                                                : Icons.color_lens_rounded,
                                        label: "Custom Accent Themes",
                                        description:
                                            "Personalize Xpenzi with custom colors, themes, and support development.",
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                  height: 13 +
                                      MediaQuery.sizeOf(context).height *
                                          0.028),
                              Products(
                                key: purchasesStateKey,
                                popRouteWithPurchase: popRouteWithPurchase,
                              ),
                              const SizedBox(height: 10),
                            ],
                          ),
                          if (canDismiss == false)
                            Opacity(
                              opacity: 0.7,
                              child: Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(top: 4),
                                child: Tappable(
                                  onTap: () async {
                                    var result = await openPopupCustom(
                                      context,
                                      barrierDismissible: false,
                                      child: const FreePremiumMessage(),
                                    );
                                    // Highlight support options
                                    if (result is bool && result == false) {
                                      purchasesStateKey.currentState
                                          ?.highlightProducts();
                                    } else if (result is bool && result == true && context.mounted) {
                                      popRoute(context);
                                    }
                                  },
                                  color: darkenPastel(
                                          Theme.of(context).colorScheme.primary,
                                          amount: 0.3)
                                      .withValues(alpha: 0.5),
                                  borderRadius: 15,
                                  child: Padding(
                                    padding:
                                        const EdgeInsetsDirectional.symmetric(
                                            horizontal: 13, vertical: 9),
                                    child: TextFont(
                                      text: "continue-for-free".tr(),
                                      fontSize: 13.5,
                                      textColor: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: MediaQuery.viewPaddingOf(context).left,
                        top: MediaQuery.viewPaddingOf(context).top,
                        right: MediaQuery.viewPaddingOf(context).right,
                      ),
                      child: IconButton(
                        padding: const EdgeInsetsDirectional.all(15),
                        icon: Icon(
                          getPlatform() == PlatformOS.isIOS
                              ? appStateSettings["outlinedIcons"]
                                  ? Icons.chevron_left_outlined
                                  : Icons.chevron_left_rounded
                              : appStateSettings["outlinedIcons"]
                                  ? Icons.arrow_back_outlined
                                  : Icons.arrow_back_rounded,
                          color: Colors.black.withValues(alpha: 0.85),
                        ),
                        onPressed: () {
                          popRoute(context);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
    bool enableSubscriptionAboutBanner =
        (getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid &&
            appStateSettings["purchaseID"] != productIDs["lifetime"]);
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Container(color: Colors.black),
              ClipRRect(
                borderRadius: BorderRadiusDirectional.circular(
                  enableSubscriptionAboutBanner ? 23 : 0,
                ),
                child: premiumPageWidget,
              ),
            ],
          ),
        ),
        if (enableSubscriptionAboutBanner)
          Container(
            color: Colors.black,
            child: Row(
              children: [
                Expanded(
                  child: Tappable(
                    borderRadius: 10,
                    onTap: () {
                      openManagePurchase();
                    },
                    color: Colors.transparent,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 15, vertical: 10),
                      child: TextFont(
                        text: "",
                        maxLines: 25,
                        textAlign: TextAlign.center,
                        richTextSpan: [
                          TextSpan(
                            text: "${"in-app-subscription-terms-1".tr()} ",
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.3),
                              fontFamily: appStateSettings["font"],
                              fontFamilyFallback: const ['Inter'],
                            ),
                          ),
                          TextSpan(
                            text: "in-app-subscription-terms-2".tr(),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.3),
                              fontFamily: appStateSettings["font"],
                              fontFamilyFallback: const ['Inter'],
                              decoration: TextDecoration.underline,
                              decorationStyle: TextDecorationStyle.solid,
                              decorationColor: Colors.white.withValues(alpha: 0.3),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class FreePremiumMessage extends StatefulWidget {
  const FreePremiumMessage({super.key});

  @override
  State<FreePremiumMessage> createState() => _FreePremiumMessageState();
}

class _FreePremiumMessageState extends State<FreePremiumMessage> {
  int remainingTime = appStateSettings["premiumPopupFreeSeen"] != true ? 26 : 0;
  @override
  void initState() {
    Future.delayed(Duration.zero, () async {
      for (int i = remainingTime; i > 0; i--) {
        if (mounted) {
          setState(() {
            remainingTime--;
          });
        }
        await Future.delayed(const Duration(milliseconds: 1000));
      }
    });
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    bool timerUp = remainingTime <= 0;
    return Column(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        TextFont(
          maxLines: 5,
          fontWeight: FontWeight.bold,
          fontSize: 22,
          text: "from-the-developer".tr(),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
        TextFont(
            maxLines: 80,
            fontSize: 15.5,
            textAlign: TextAlign.start,
            text: "developer-message-1".tr() +
                (appStateSettings["premiumPopupFreeSeen"]
                    ? "."
                    : " ${"developer-message-1-1".tr()}")),
        const SizedBox(height: 10),
        TextFont(
            maxLines: 80,
            fontSize: 15.5,
            textAlign: TextAlign.start,
            text: "developer-message-2".tr()),
        const SizedBox(height: 15),
        Row(
          children: [
            Expanded(
              child: Button(
                fontSize: 14,
                expandedLayout: true,
                label: "support".tr(),
                onTap: () {
                  if (timerUp) {
                    updateSettings("premiumPopupFreeSeen", true,
                        updateGlobalState: false);
                  }
                  popRoute(context, false); //Pop current popup route
                },
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: AnimatedOpacity(
                opacity: timerUp ? 1 : 0.5,
                duration: const Duration(milliseconds: 500),
                child: Button(
                  fontSize: 14,
                  expandedLayout: true,
                  label: "unlock-for-free".tr() +
                      (timerUp == false
                          ? (" ($remainingTime)")
                          : ""),
                  onTap: () {
                    if (timerUp) {
                      updateSettings("premiumPopupFreeSeen", true,
                          updateGlobalState: false);
                      popRoute(context, true);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        AnimatedExpanded(
          expand: !(timerUp),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(top: 8.0),
            child: Button(
              fontSize: 14,
              expandedLayout: true,
              label: "no-free-stuff".tr(),
              onTap: () {
                popRoute(context); //Pop current route
                popRoute(context, false); //Pop premium page route
              },
              color: Theme.of(context).colorScheme.tertiaryContainer,
              textColor: Theme.of(context).colorScheme.onTertiaryContainer,
            ),
          ),
        ),
      ],
    );
  }
}

class XpenziProBanner extends StatelessWidget {
  const XpenziProBanner({this.large = false, this.fontColor, super.key});
  final bool large;
  final Color? fontColor;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      direction: Axis.horizontal,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextFont(
          text: globalAppName,
          fontWeight: FontWeight.bold,
          fontSize: large ? 35 : 23,
          textColor: fontColor ?? Colors.black,
        ),
        const SizedBox(width: 2),
        TextPill(fontSize: large ? 21 : 15, text: "Pro"),
      ],
    );
  }
}

class TextPill extends StatelessWidget {
  const TextPill({required this.text, required this.fontSize, super.key});
  final String text;
  final double fontSize;
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsetsDirectional.symmetric(horizontal: 5),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        borderRadius: BorderRadiusDirectional.circular(100),
        boxShadow: boxShadowGeneral(context),
      ),
      child: TextFont(
        text: text,
        textColor: Theme.of(context).colorScheme.onPrimary,
        fontWeight: FontWeight.bold,
        fontSize: fontSize,
      ),
    );
  }
}

openManagePurchase() {
  if (appStateSettings["purchaseID"] == productIDs["lifetime"]) {
    return;
  } else if (getPlatform(ignoreEmulation: true) == PlatformOS.isIOS) {
    openUrl("https://apps.apple.com/account/subscriptions");
  } else if (appStateSettings["purchaseID"] == productIDs["monthly"]) {
    openUrl(
        "https://play.google.com/store/account/subscriptions?sku=xpenzi.pro.monthly&package=com.navlinlabs.xpenzi");
  } else if (appStateSettings["purchaseID"] == productIDs["yearly"]) {
    openUrl(
        "https://play.google.com/store/account/subscriptions?sku=xpenzi.pro.yearly&package=com.navlinlabs.xpenzi");
  } else {
    if (getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid) {
      openUrl("https://play.google.com/store/account/subscriptions");
    }
  }
}

class ManageSubscription extends StatelessWidget {
  const ManageSubscription({super.key});

  @override
  Widget build(BuildContext context) {
    String? currentPlanName;
    if (appStateSettings["purchaseID"] == productIDs["lifetime"]) {
      currentPlanName = "lifetime".tr();
    } else if (appStateSettings["purchaseID"] == productIDs["monthly"]) {
      currentPlanName = "monthly".tr().capitalizeFirst;
    } else if (appStateSettings["purchaseID"] == productIDs["yearly"]) {
      currentPlanName = "yearly".tr().capitalizeFirst;
    }
    return Tappable(
      onTap: () {
        openManagePurchase();
      },
      color: dynamicPastel(
        context,
        Theme.of(context).colorScheme.primaryContainer,
        amountDark: 0.2,
        amountLight: 0.6,
      ).withValues(alpha: 0.45),
      borderRadius: 15,
      child: Container(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 35, vertical: 15),
        child: Column(
          children: [
            appStateSettings["purchaseID"] == productIDs["lifetime"]
                ? TextFont(
                    text: "already-purchased".tr(),
                    fontSize: 16,
                  )
                : TextFont(
                    text: "current-plan".tr(),
                    fontSize: 16,
                  ),
            const SizedBox(height: 10),
            XpenziProBanner(fontColor: getColor(context, "black")),
            TextFont(
              text: currentPlanName ?? "",
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
            const SizedBox(height: 10),
            appStateSettings["purchaseID"] == productIDs["lifetime"]
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 10, vertical: 4),
                    child: Tappable(
                      borderRadius: 15,
                      color: dynamicPastel(
                        context,
                        Theme.of(context).colorScheme.primaryContainer,
                        amountDark: 0.2,
                        amountLight: 0.6,
                      ).withValues(alpha: 0.45),
                      onTap: () async {
                        openManagePurchase();
                      },
                      child: Container(
                        padding: const EdgeInsetsDirectional.symmetric(
                            vertical: 6, horizontal: 13),
                        child: TextFont(
                          text: "manage".tr(),
                          fontSize: 12,
                          textColor:
                              getColor(context, "black").withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

void listenToPurchaseUpdated({
  required List<PurchaseDetails> purchaseDetailsList,
  required BuildContext context,
  required bool popRouteWithPurchase,
}) {
  // ignore: avoid_function_literals_in_foreach_calls
  purchaseDetailsList.forEach((PurchaseDetails purchaseDetails) async {
    if (productIDs.values.toSet().contains(purchaseDetails.productID)) {
      if (purchaseDetails.status == PurchaseStatus.purchased ||
          purchaseDetails.status == PurchaseStatus.restored) {
        updateSettings("purchaseID", purchaseDetails.productID,
            updateGlobalState: false, pagesNeedingRefresh: [3]);
        print("Purchased ${purchaseDetails.productID}");
        if (popRouteWithPurchase == true) {
          popRoute(null, true);
        }
      }

      if (purchaseDetails.status == PurchaseStatus.pending) {
        print("Loading purchase");
      } else {
        if (purchaseDetails.status == PurchaseStatus.error ||
            purchaseDetails.status == PurchaseStatus.canceled) {
          if (navigatorKey.currentContext != null) {
            SnackBar snackBar = SnackBar(
              content: Text('error-processing-order'.tr()),
            );
            ScaffoldMessenger.of(navigatorKey.currentContext!)
                .showSnackBar(snackBar);
          }
        } else if (purchaseDetails.status == PurchaseStatus.purchased) {
          if (navigatorKey.currentContext != null) {
            SnackBar snackBar = SnackBar(
              content: Text('order-confirmation'.tr()),
            );
            ScaffoldMessenger.of(navigatorKey.currentContext!)
                .showSnackBar(snackBar);
          }
        }
        if (purchaseDetails.pendingCompletePurchase) {
          await InAppPurchase.instance.completePurchase(purchaseDetails);
        }
      }
    }
  });
}

Future<Map<String, ProductDetails>> initializeStoreAndPurchases(
    {required BuildContext context, required bool popRouteWithPurchase}) async {
  if (tryStoreEnabled == true) {
    try {
      print("Loading Store");
      final bool available = await InAppPurchase.instance.isAvailable();
      if (available) {
        //Reset any purchases if we can connect to the store, they will be restored if a purchase was made
        updateSettings("purchaseID", null, updateGlobalState: false);

        Stream<List<PurchaseDetails>> purchaseUpdated =
            InAppPurchase.instance.purchaseStream;
        purchaseListener?.cancel();
        purchaseListener = purchaseUpdated.listen(
          (purchaseDetailsList) {
            listenToPurchaseUpdated(
              purchaseDetailsList: purchaseDetailsList,
              context: context,
              popRouteWithPurchase: popRouteWithPurchase,
            );
          },
          onDone: () {
            purchaseListener?.cancel();
            purchaseListener = null;
          },
          onError: (error) {
            print(error);
            purchaseListener = null;
          },
        );
        final ProductDetailsResponse response = await InAppPurchase.instance
            .queryProductDetails(productIDs.values.toSet());
        if (response.notFoundIDs.isNotEmpty) {
          print("Some products not found...");
        } else {
          storeProducts = {
            for (var product in response.productDetails) product.id: product
          };
          print("Products Loaded");
          print(storeProducts);
        }
        print("Restoring any purchases");
        await InAppPurchase.instance.restorePurchases();
        return storeProducts;
      }
    } catch (e) {
      print("Store initialization skipped cleanly: $e");
    }
  }

  // Can't connect to store, don't show popup
  premiumPopupEnabled = false;
  return {};
}

Future restorePurchases(BuildContext context) async {
  if (storeProducts.isEmpty) {
    SnackBar snackBar = SnackBar(
      content: Text('error-processing-order'.tr()),
    );
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  } else {
    await InAppPurchase.instance.restorePurchases();
    SnackBar snackBar = SnackBar(
      content: Text('any-previous-purchases-restored'.tr()),
      action: getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid
          ? SnackBarAction(
              label: "help".tr().capitalizeFirst,
              onPressed: () {
                showHelpRestorePopup(context);
              })
          : null,
    );
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }
}

showHelpRestorePopup(BuildContext context) {
  openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.shop_2_outlined
        : Icons.shop_2_rounded,
    title: "restore-purchases".tr(),
    description: "restore-purchases-help".tr(),
    onCancel: () => popRoute(context),
    onCancelLabel: "close".tr(),
    onSubmitLabel: "contact".tr(),
    onSubmit: () async {
      bool openResult = await openUrl('mailto:navlinlabs@gmail.com');
      if (openResult == false) copyToClipboard("navlinlabs@gmail.com");
    },
    onExtra: () =>
        openUrl("https://github.com/linson-cv/Xpenzi-Expense-Tracker/blob/main/assets/faq.md"),
    onExtraLabel: "FAQ".tr(),
  );
}

bool hidePremiumPopup() {
  return premiumPopupEnabled == false ||
      appStateSettings["purchaseID"] != null ||
      appStateSettings["previewDemo"] == true;
}

Future<bool> premiumPopupPushRoute(BuildContext context) async {
  if (hidePremiumPopup()) return true;
  dynamic result = await pushRoute(
    context,
    const PremiumPage(
      popRouteWithPurchase: true,
    ),
  );
  if (result == true) {
    return true;
  } else {
    return false;
  }
}

Future<bool> premiumPopupBudgets(BuildContext context) async {
  if (hidePremiumPopup()) return true;
  if ((await database.getAllBudgets()).isNotEmpty) {
    if (await premiumPopupPushRoute(context) == true) {
      return true;
    } else {
      popRoute(context);
      return false;
    }
  } else {
    return true;
  }
}

Future<bool> premiumPopupObjectives(BuildContext context,
    {required ObjectiveType objectiveType}) async {
  if (hidePremiumPopup()) return true;
  if ((await database.getAllObjectives(objectiveType: objectiveType)).isNotEmpty) {
    if (await premiumPopupPushRoute(context) == true) {
      return true;
    } else {
      popRoute(context);
      return false;
    }
  } else {
    return true;
  }
}

Future<bool> premiumPopupPastBudgets(BuildContext context) async {
  if (hidePremiumPopup()) return true;
  if (await premiumPopupPushRoute(context) == true) {
    return true;
  } else {
    popRoute(context);
    return false;
  }
}

Future premiumPopupAddTransaction(BuildContext context) async {
  if (hidePremiumPopup()) return true;

  print("Checking premium before adding transaction - ${appStateSettings["premiumPopupAddTransactionCount"]}");

  try {
    DateTime.parse(appStateSettings["premiumPopupAddTransactionLastShown"]);
  } catch (e) {
    print("Error parsing date for premium popup, resetting...");
    updateSettings(
        "premiumPopupAddTransactionLastShown", DateTime.now().toString(),
        updateGlobalState: false);
  }

  if (DateTime.parse(appStateSettings["premiumPopupAddTransactionLastShown"])
          .add(const Duration(days: 1))
          .isBefore(DateTime.now()) &&
      appStateSettings["premiumPopupAddTransactionCount"] > 5) {
    updateSettings("premiumPopupAddTransactionCount", 0,
        updateGlobalState: false);
    updateSettings(
        "premiumPopupAddTransactionLastShown", DateTime.now().toString(),
        updateGlobalState: false);
    await pushRoute(
      context,
      const PremiumPage(
        popRouteWithPurchase: true,
        canDismiss: true,
      ),
    );
  }

  // Always return true, this is not an enforced feature
  return true;
}

class Products extends StatefulWidget {
  const Products({this.popRouteWithPurchase = false, super.key});
  final bool popRouteWithPurchase;

  @override
  State<Products> createState() => ProductsState();
}

class ProductsState extends State<Products> {
  bool hasProducts = storeProducts.isNotEmpty;
  bool loading = true;
  bool animateHighlightProducts = false;

  void refreshState() {
    print("refresh products");
    setState(() {});
  }

  void highlightProducts() {
    print("highlight products");
    setState(() {
      animateHighlightProducts = true;
    });
  }

  @override
  void initState() {
    Future.delayed(Duration.zero, () async {
      Map<String, ProductDetails> products = await initializeStoreAndPurchases(
        context: context,
        popRouteWithPurchase: widget.popRouteWithPurchase,
      );
      if (!mounted) return;
      setState(() {
        hasProducts = products.isNotEmpty;
        loading = false;
      });
    });
    Future.delayed(const Duration(milliseconds: 3500), () async {
      if (mounted && loading) {
        setState(() {
          loading = false;
        });
      }
    });
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 700),
      child: appStateSettings["purchaseID"] != null
          ? const ManageSubscription()
          : kIsWeb || hasProducts == false
              ? loading == true
                  ? const SizedBox.shrink()
                  : StatusBox(
                      title: "Free Launch Offer",
                      description:
                          "All Xpenzi Pro features are unlocked free for early users during our launch offer. Paid plans coming soon!",
                      icon: appStateSettings["outlinedIcons"]
                          ? Icons.auto_awesome_outlined
                          : Icons.auto_awesome_rounded,
                      color: Theme.of(context).colorScheme.primary,
                      forceDark: true,
                    )
              : Padding(
                  padding: EdgeInsetsDirectional.symmetric(
                      horizontal:
                          getHorizontalPaddingConstrained(context) + 28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadiusDirectional.circular(20),
                          child: FlashingContainer(
                            isAnimating: animateHighlightProducts,
                            backgroundColor:
                                Theme.of(context).colorScheme.primary,
                            loopCount: 2,
                            flashDuration: const Duration(milliseconds: 650),
                            child: Container(
                              color: dynamicPastel(
                                context,
                                Theme.of(context).colorScheme.primaryContainer,
                                amountDark: 0.2,
                                amountLight: 0.6,
                              ).withValues(alpha: 0.45),
                              child: Column(
                                children: [
                                  Builder(
                                    builder: (context) {
                                      if (storeProducts[productIDs["yearly"]] ==
                                              null ||
                                          storeProducts[
                                                  productIDs["monthly"]] ==
                                              null) {
                                        return const SizedBox.shrink();
                                      }
                                      final double monthlyPrice =
                                          storeProducts[productIDs["monthly"]]!
                                              .rawPrice;
                                      final double monthlyPriceForYear =
                                          (monthlyPrice * 12);
                                      return storeProducts[
                                                  productIDs["yearly"]] ==
                                              null
                                          ? const SizedBox.shrink()
                                          : SubscriptionOption(
                                              label:
                                                  "yearly".tr().capitalizeFirst,
                                              price: storeProducts[
                                                      productIDs["yearly"]]!
                                                  .price,
                                              extraPadding:
                                                  const EdgeInsetsDirectional.only(
                                                      top: 13 / 2),
                                              onTap: () {
                                                InAppPurchase.instance
                                                    .buyNonConsumable(
                                                  purchaseParam: PurchaseParam(
                                                    productDetails:
                                                        storeProducts[
                                                            productIDs[
                                                                "yearly"]]!,
                                                  ),
                                                );
                                              },
                                              originalPrice: storeProducts[
                                                          productIDs["yearly"]]!
                                                      .currencySymbol +
                                                  monthlyPriceForYear
                                                      .toStringAsFixed(2),
                                            );
                                    },
                                  ),
                                  storeProducts[productIDs["monthly"]] == null
                                      ? const SizedBox.shrink()
                                      : SubscriptionOption(
                                          label: "monthly".tr().capitalizeFirst,
                                          price: storeProducts[
                                                  productIDs["monthly"]]!
                                              .price,
                                          onTap: () {
                                            InAppPurchase.instance
                                                .buyNonConsumable(
                                              purchaseParam: PurchaseParam(
                                                productDetails: storeProducts[
                                                    productIDs["monthly"]]!,
                                              ),
                                            );
                                          },
                                        ),
                                  storeProducts[productIDs["lifetime"]] == null
                                      ? const SizedBox.shrink()
                                      : SubscriptionOption(
                                          label:
                                              "lifetime".tr().capitalizeFirst,
                                          price: storeProducts[
                                                  productIDs["lifetime"]]!
                                              .price,
                                          extraPadding:
                                              const EdgeInsetsDirectional.only(
                                                  bottom: 13 / 2),
                                          onTap: () {
                                            InAppPurchase.instance
                                                .buyNonConsumable(
                                              purchaseParam: PurchaseParam(
                                                productDetails: storeProducts[
                                                    productIDs["lifetime"]]!,
                                              ),
                                            );
                                          },
                                        ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 10, vertical: 4),
                          child: Tappable(
                            borderRadius: 15,
                            color: dynamicPastel(
                              context,
                              Theme.of(context).colorScheme.primaryContainer,
                              amountDark: 0.2,
                              amountLight: 0.6,
                            ).withValues(alpha: 0.45),
                            onTap: () async {
                              restorePurchases(context);
                            },
                            child: Container(
                              padding: const EdgeInsetsDirectional.symmetric(
                                  vertical: 6, horizontal: 13),
                              child: TextFont(
                                text: "restore-purchases".tr(),
                                fontSize: 12,
                                textColor:
                                    getColor(context, "black").withValues(alpha: 0.5),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }
}

class SubscriptionFeature extends StatelessWidget {
  const SubscriptionFeature({
    required this.iconData,
    required this.label,
    this.description,
    super.key,
  });
  final IconData iconData;
  final String label;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 10),
      child: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadiusDirectional.circular(100),
              color: Theme.of(context).colorScheme.primary,
              boxShadow: boxShadowGeneral(context),
            ),
            padding: const EdgeInsetsDirectional.all(10),
            child: Icon(
              iconData,
              size: 23,
              color: Theme.of(context).colorScheme.onPrimary,
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFont(
                  text: label,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  textColor: Colors.black,
                  maxLines: 3,
                ),
                description != null
                    ? TextFont(
                        text: description!,
                        fontSize: 13,
                        textColor: Colors.black,
                        maxLines: 5,
                      )
                    : const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SubscriptionOption extends StatelessWidget {
  const SubscriptionOption({
    required this.label,
    required this.price,
    this.originalPrice,
    required this.onTap,
    this.extraPadding,
    super.key,
  });
  final String label;
  final String price;
  final String? originalPrice;
  final VoidCallback onTap;
  final EdgeInsetsDirectional? extraPadding;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Tappable(
            onTap: onTap,
            color: Colors.transparent,
            borderRadius: 0,
            child: Padding(
              padding: extraPadding ?? EdgeInsetsDirectional.zero,
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 26, vertical: 13),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  direction: Axis.horizontal,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextFont(
                      text: label,
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                      textColor: getColor(context, "black"),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        TextFont(
                          text: "",
                          richTextSpan: [
                            TextSpan(
                              text: originalPrice,
                              style: TextStyle(
                                decoration: TextDecoration.lineThrough,
                                decorationStyle: TextDecorationStyle.solid,
                                decorationColor: getColor(context, "black")
                                    .withValues(alpha: 0.65),
                                color:
                                    getColor(context, "black").withValues(alpha: 0.7),
                                fontSize: 14,
                                fontFamily: appStateSettings["font"],
                                fontFamilyFallback: const ['Inter'],
                              ),
                            ),
                            TextSpan(
                              text: originalPrice == null ? null : "  ",
                              style: TextStyle(
                                fontSize: 12,
                                fontFamily: appStateSettings["font"],
                                fontFamilyFallback: const ['Inter'],
                              ),
                            ),
                            TextSpan(
                              text: price,
                              style: TextStyle(
                                color: getColor(context, "black"),
                                fontSize: 17,
                                fontFamily: appStateSettings["font"],
                                fontFamilyFallback: const ['Inter'],
                              ),
                            ),
                          ],
                          fontSize: 17,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class LockedFeature extends StatelessWidget {
  const LockedFeature(
      {required this.child, this.actionAfter, this.showLock = false, super.key});
  final Widget child;
  final Function? actionAfter;
  final bool showLock;

  @override
  Widget build(BuildContext context) {
    Widget child = IgnorePointer(child: this.child);
    if (showLock) {
      child = Stack(
        alignment: AlignmentDirectional.center,
        children: [
          IgnorePointer(child: this.child),
          Icon(appStateSettings["outlinedIcons"]
              ? Icons.lock_outlined
              : Icons.lock_rounded),
        ],
      );
    }
    return Tappable(
      onTap: () async {
        bool result = await premiumPopupPushRoute(context);
        if (actionAfter != null && result == true) actionAfter!();
      },
      borderRadius: 20,
      color: Colors.transparent,
      child: child,
    );
  }
}

class FadeOutAndLockFeature extends StatefulWidget {
  const FadeOutAndLockFeature({
    required this.child,
    this.actionAfter,
    this.hasInitiallyDismissed = false,
    this.fadeOutQuick = false,
    super.key,
  });
  final Widget child;
  final VoidCallback? actionAfter;
  final bool hasInitiallyDismissed;
  final bool fadeOutQuick;

  @override
  State<FadeOutAndLockFeature> createState() => _FadeOutAndLockFeatureState();
}

class _FadeOutAndLockFeatureState extends State<FadeOutAndLockFeature> {
  bool fadeIn = false;
  bool dismissedPremium = false;

  @override
  void initState() {
    Future.delayed(Duration.zero, () {
      if (hidePremiumPopup() == false) {
        setState(() {
          fadeIn = true;
        });
      }
    });
    super.initState();
  }

  void openPremiumPopup() async {
    bool result = await premiumPopupPushRoute(context);
    if (result == true) {
      if (widget.actionAfter != null) widget.actionAfter!();
      setState(() {
        dismissedPremium = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (hidePremiumPopup() ||
        dismissedPremium ||
        widget.hasInitiallyDismissed) {
      return widget.child;
    }
    return Tappable(
      color: Colors.transparent,
      borderRadius: 15,
      onTap: openPremiumPopup,
      child: Stack(
        alignment: AlignmentDirectional.center,
        children: [
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: fadeIn ? 0.23 : 1,
              duration: widget.fadeOutQuick
                  ? const Duration(milliseconds: 0)
                  : const Duration(milliseconds: 5000),
              child: AnimatedOpacity(
                opacity: fadeIn ? 0.25 : 1,
                duration: const Duration(milliseconds: 500),
                child: widget.child,
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: fadeIn ? 1 : 0,
            duration: const Duration(milliseconds: 500),
            child: Column(
              children: [
                TextFont(
                  text: "unlock-with".tr(),
                  fontSize: 15,
                ),
                const SizedBox(height: 5),
                XpenziProBanner(fontColor: getColor(context, "black")),
                const SizedBox(height: 15),
                LowKeyButton(
                  onTap: openPremiumPopup,
                  text: "learn-more".tr().capitalizeFirstofEach,
                  color: dynamicPastel(
                    context,
                    Theme.of(context).colorScheme.secondaryContainer,
                    amount: 0.4,
                  ).withValues(alpha: 0.8),
                )
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PremiumBackground extends StatelessWidget {
  const PremiumBackground(
      {this.disableAnimation = false, this.purchased = false, super.key});
  final bool disableAnimation;
  final bool purchased;

  @override
  Widget build(BuildContext context) {
    Widget background = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          tileMode: TileMode.mirror,
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            dynamicPastel(
                context,
                Theme.of(context).brightness == Brightness.light
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.tertiary,
                amountDark: 0,
                amountLight: 0.4),
            dynamicPastel(
                context,
                Theme.of(context).brightness == Brightness.light
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.primary,
                amountDark: 0,
                amountLight: 0.4),
            dynamicPastel(
                context,
                Theme.of(context).brightness == Brightness.light
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.tertiary,
                amountDark: 0,
                amountLight: 0.4),
          ],
          stops: disableAnimation
              ? [0, 0.4, 2.5]
              : [
                  0,
                  0.3,
                  1.3,
                ],
        ),
        backgroundBlendMode: BlendMode.srcOver,
      ),
      child: disableAnimation
          ? Container()
          : PlasmaRenderer(
              type: PlasmaType.infinity,
              particles: 7,
              color: Theme.of(context).brightness == Brightness.light
                  ? const Color(0x28B4B4B4)
                  : const Color(0x44B6B6B6),
              blur: 0.4,
              size: 0.8,
              speed: Theme.of(context).brightness == Brightness.light ? 4 : 3,
              offset: 0,
              blendMode: BlendMode.plus,
              particleType: ParticleType.atlas,
              variation1: 0,
              variation2: 0,
              variation3: 0,
              rotation: 0,
            ),
    );
    if (disableAnimation) {
      return BreathingWidget(
        curve: Curves.easeIn,
        duration: const Duration(milliseconds: 1000),
        endScale: 1.7,
        child: background,
      );
    } else {
      return background;
    }
  }
}

class PremiumBanner extends StatelessWidget {
  const PremiumBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    double borderRadius = 15;
    bool purchased = appStateSettings["purchaseID"] != null;

    return Container(
      decoration: BoxDecoration(
          boxShadow: boxShadowSharp(context),
          borderRadius: BorderRadiusDirectional.circular(borderRadius)),
      margin: const EdgeInsetsDirectional.symmetric(horizontal: 9, vertical: 0),
      child: OpenContainerNavigation(
        borderRadius: borderRadius,
        openPage: const PremiumPage(canDismiss: true, popRouteWithPurchase: false),
        closedColor: Theme.of(context).brightness == Brightness.light
            ? Theme.of(context).colorScheme.secondaryContainer
            : Theme.of(context).colorScheme.secondary,
        button: (openContainer) {
          return Tappable(
            color: Colors.transparent,
            borderRadius: borderRadius,
            onTap: () {
              if (kIsWeb) {
                openUrl("mailto:navlinlabs@gmail.com");
              } else {
                openContainer();
              }
            },
            child: ClipRRect(
              borderRadius: BorderRadiusDirectional.circular(15),
              child: IntrinsicHeight(
                child: Stack(
                  children: [
                    Opacity(
                      opacity: Theme.of(context).brightness == Brightness.light
                          ? 0.7
                          : 0.9,
                      child: PremiumBackground(
                        purchased: purchased,
                        disableAnimation: appStateSettings["appAnimations"] !=
                                AppAnimations.all.index ||
                            getPlatform() == PlatformOS.isIOS ||
                            kIsWeb ||
                            appStateSettings["batterySaver"] == true,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                          start: 25, end: 17, top: 17, bottom: 17),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const XpenziProBanner(),
                                    if (purchased || storeProducts.isEmpty)
                                      Container(
                                        margin:
                                            const EdgeInsetsDirectional.symmetric(
                                                horizontal: 5),
                                        padding:
                                            const EdgeInsetsDirectional.symmetric(
                                                horizontal: 12,
                                                vertical: 5),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .secondaryContainer,
                                          borderRadius:
                                              BorderRadiusDirectional
                                                  .circular(100),
                                          boxShadow:
                                              boxShadowGeneral(context),
                                        ),
                                        child: TextFont(
                                          text: purchased
                                              ? (appStateSettings["purchaseID"] ==
                                                      productIDs["lifetime"]
                                                  ? "lifetime".tr()
                                                  : "active".tr())
                                              : "Free Offer",
                                          textColor: Theme.of(context)
                                              .colorScheme
                                              .onSecondaryContainer
                                              .withValues(alpha: 0.85),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                  ],
                                ),
                                purchased
                                    ? const SizedBox.shrink()
                                    : Row(
                                        children: [
                                          Flexible(
                                            child: TextFont(
                                              text: storeProducts.isEmpty
                                                  ? "All Pro features unlocked free as an initial launch offer"
                                                  : "${"budget-like-a-pro".tr()} $globalAppName Pro",
                                              fontSize: 15,
                                              maxLines: 3,
                                              textColor: Colors.black,
                                            ),
                                          ),
                                        ],
                                      ),
                              ],
                            ),
                          ),
                          appStateSettings["purchaseID"] != null
                              ? const SizedBox.shrink()
                              : Icon(
                                  appStateSettings["outlinedIcons"]
                                      ? Icons.arrow_forward_ios_outlined
                                      : Icons.arrow_forward_ios_rounded,
                                  color: Colors.black,
                                  size: 20,
                                )
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
