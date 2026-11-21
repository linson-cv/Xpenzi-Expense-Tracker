import 'dart:async';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart' hide AppSettings;
import 'package:budget/functions.dart';
import 'package:budget/pages/addEmailTemplate.dart';
import 'package:budget/pages/aiSettingsPage.dart';
import 'package:budget/pages/autoTransactionsPageEmail.dart';
import 'package:budget/struct/ai/aiManager.dart';
import 'package:budget/struct/ai/aiProvider.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openContainerNavigation.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/statusBox.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:budget/struct/localNlpParser.dart';
import 'package:notification_listener_service/notification_event.dart';
import 'package:notification_listener_service/notification_listener_service.dart';

class OfflineIntelligencePage extends StatefulWidget {
  const OfflineIntelligencePage({super.key});

  @override
  State<OfflineIntelligencePage> createState() => _OfflineIntelligencePageState();
}

class _OfflineIntelligencePageState extends State<OfflineIntelligencePage>
    with WidgetsBindingObserver {
  bool isPermissionGranted = false;
  bool isBatteryUnrestricted = false;
  bool isCheckingPermission = true;
  bool _showAllCapturedLogs = false;
  StreamSubscription<ServiceNotificationEvent>? _uiNotificationSub;

  ({String appName, String title, String content}) _parseNotificationLogSummary(
      String rawLog) {
    String pkg = "";
    String title = "";
    String content = "";
    for (final line in rawLog.split('\n')) {
      final trimmed = line.trim();
      final lower = trimmed.toLowerCase();
      if (lower.startsWith("package name:")) {
        pkg = trimmed.substring("package name:".length).trim();
      } else if (lower.startsWith("notification title:")) {
        title = trimmed.substring("notification title:".length).trim();
      } else if (lower.startsWith("notification content:")) {
        content = trimmed.substring("notification content:".length).trim();
      }
    }
    final appName =
        pkg.isNotEmpty ? getReadableAppNameFromPackage(pkg) : "Notification";
    if (title.isEmpty || title == "null") {
      title = appName;
    }
    if (content.isEmpty || content == "null") {
      content = rawLog.replaceAll('\n', ' ').trim();
    }
    return (appName: appName, title: title, content: content);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
    if (getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid) {
      _uiNotificationSub = NotificationListenerService.notificationsStream.listen((event) {
        if (mounted) {
          setState(() {});
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermission();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _uiNotificationSub?.cancel();
    super.dispose();
  }

  Future<void> _checkPermission() async {
    setState(() => isCheckingPermission = true);
    if (getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid) {
      bool status = await safeIsNotificationPermissionGranted();
      bool batteryStatus = await isIgnoringBatteryOptimizationsAndroid();
      if (mounted) {
        setState(() {
          isPermissionGranted = status;
          isBatteryUnrestricted = batteryStatus;
          isCheckingPermission = false;
        });
      }
    } else {
      if (mounted) {
        setState(() {
          isPermissionGranted = false;
          isBatteryUnrestricted = false;
          isCheckingPermission = false;
        });
      }
    }
  }

  Future<void> _loadDefaultTemplates() async {
    HapticFeedback.mediumImpact();
    int added = await populateDefaultScannerTemplatesIfEmpty(forceAll: true);
    if (mounted) {
      openSnackbar(
        SnackbarMessage(
          title: "Default Presets Installed",
          description: "Loaded all $added ready-to-use bank & payment templates",
          icon: Icons.check_circle_rounded,
        ),
      );
      setState(() {});
    }
  }

  void _openAppFilterBottomSheet(BuildContext context) {
    String currentRaw = (appStateSettings["notificationAllowedPackages"] ?? "").toString();
    List<String> selectedKeywords = currentRaw
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();

    // Collect package names from captured logs
    Set<String> detectedPackages = {};
    for (String log in recentCapturedNotifications) {
      for (String line in log.split('\n')) {
        if (line.toLowerCase().startsWith("package name:")) {
          String pkg = line.replaceFirst(RegExp(r'package name:\s*', caseSensitive: false), '').trim();
          if (pkg.isNotEmpty) detectedPackages.add(pkg);
        }
      }
    }

    final List<Map<String, String>> presets = [
      {"name": "SMS & Messages", "key": "sms,mms,messaging,telephony,samsung.android.messaging,google.android.apps.messaging", "desc": "All device SMS & messaging apps", "icon": "sms"},
      {"name": "Google Pay", "key": "com.google.android.apps.nbu.paisa.user,com.google.android.apps.walletnfcrel,gpay", "desc": "GPay UPI & Wallet payments", "icon": "gpay"},
      {"name": "PhonePe", "key": "com.phonepe.app,phonepe", "desc": "PhonePe wallet & UPI", "icon": "phonepe"},
      {"name": "Paytm", "key": "net.one97.paytm,paytm", "desc": "Paytm UPI & wallet", "icon": "paytm"},
      {"name": "Banking & Cards", "key": "bank,card,citi,hdfc,icici,sbi,chase,wellsfargo,bofa,revolut,axis,kotak", "desc": "Bank transaction alerts & apps", "icon": "bank"},
      {"name": "WhatsApp Pay", "key": "com.whatsapp,whatsapp", "desc": "WhatsApp payment alerts", "icon": "whatsapp"},
      {"name": "CRED", "key": "com.dreamplug.androidapp,cred", "desc": "CRED credit card & UPI alerts", "icon": "cred"},
      {"name": "Amazon Pay", "key": "in.amazon.mShop.android.shopping,com.amazon.mShop.android.shopping,amazon", "desc": "Amazon Pay UPI alerts", "icon": "amazon"},
    ];

    TextEditingController customController = TextEditingController();

    openBottomSheet(
      context,
      StatefulBuilder(
        builder: (context, setSheetState) {
          List<String> splitKeys(String key) {
            return key
                .split(',')
                .map((e) => e.trim().toLowerCase())
                .where((e) => e.isNotEmpty)
                .toList();
          }

          bool isSelected(String key) {
            final subKeys = splitKeys(key);
            return subKeys.isNotEmpty &&
                subKeys.any((sk) => selectedKeywords.contains(sk));
          }

          void toggleSelection(String key) {
            final subKeys = splitKeys(key);
            if (isSelected(key)) {
              selectedKeywords.removeWhere((k) => subKeys.contains(k));
            } else {
              for (final sk in subKeys) {
                if (!selectedKeywords.contains(sk)) {
                  selectedKeywords.add(sk);
                }
              }
            }
            setSheetState(() {});
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.apps_rounded,
                        color: Theme.of(context).colorScheme.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFont(
                            text: "Select Apps & Services",
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          TextFont(
                            text: selectedKeywords.isEmpty
                                ? "Currently listening to ALL apps & SMS"
                                : "${selectedKeywords.length} filter keyword${selectedKeywords.length > 1 ? 's' : ''} active",
                            fontSize: 12.5,
                            textColor: getColor(context, "textLight"),
                          ),
                        ],
                      ),
                    ),
                    if (selectedKeywords.isNotEmpty)
                      IconButton(
                        tooltip: "Allow All Apps",
                        icon: const Icon(Icons.clear_all_rounded, size: 22),
                        onPressed: () {
                          selectedKeywords.clear();
                          setSheetState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.tertiaryContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFont(
                          text:
                              "Note: Notifications from non-whitelisted apps are ignored. Custom keywords must match the Android Package ID (e.g. com.whatsapp, com.google.android.apps.messaging).",
                          fontSize: 11.5,
                          textColor: Theme.of(context).colorScheme.onTertiaryContainer,
                          maxLines: 4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextFont(
                  text: "Popular Payment Apps & Services",
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  textColor: getColor(context, "textLight"),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var preset in presets)
                      FilterChip(
                        label: Text(preset["name"]!),
                        selected: isSelected(preset["key"]!),
                        onSelected: (_) => toggleSelection(preset["key"]!),
                        selectedColor: Theme.of(context).colorScheme.primaryContainer,
                        checkmarkColor: Theme.of(context).colorScheme.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                  ],
                ),
                if (detectedPackages.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  TextFont(
                    text: "Detected from Recent Notifications",
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    textColor: getColor(context, "textLight"),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (String pkg in detectedPackages)
                        FilterChip(
                          label: Text(pkg.split('.').last.capitalizeFirst),
                          selected: isSelected(pkg),
                          onSelected: (_) => toggleSelection(pkg),
                          selectedColor: Theme.of(context).colorScheme.secondaryContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                TextFont(
                  text: "Add Custom Package / Keyword",
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  textColor: getColor(context, "textLight"),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customController,
                        decoration: InputDecoration(
                          hintText: "e.g. revolut, sbi, chase",
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          filled: true,
                          fillColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Button(
                      label: "Add",
                      icon: Icons.add_rounded,
                      padding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 10),
                      onTap: () {
                        if (customController.text.trim().isNotEmpty) {
                          toggleSelection(customController.text.trim());
                          customController.clear();
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Button(
                        label: "Cancel",
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        textColor: getColor(context, "blackAndWhite"),
                        onTap: () => popRoute(context),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Button(
                        label: "Apply Selection",
                        color: Theme.of(context).colorScheme.primary,
                        textColor: Theme.of(context).colorScheme.onPrimary,
                        onTap: () async {
                          await updateSettings(
                            "notificationAllowedPackages",
                            selectedKeywords.join(','),
                            updateGlobalState: true,
                          );
                          popRoute(context);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isScanningActive =
        appStateSettings["notificationScanning"] == true && isPermissionGranted;

    return PageFramework(
      title: "Auto-Detect SMS",
      dragDownToDismiss: true,
      actions: [
        IconButton(
          tooltip: "Refresh Permissions & Logs",
          icon: const Icon(Icons.refresh_rounded),
          onPressed: () {
            _checkPermission();
            setState(() {});
          },
        ),
      ],
      listWidgets: [
        // Highlight Header
        SettingsGroupCard(
          title: "On-Device Private Engine",
          icon: Icons.lock_outline_rounded,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isScanningActive
                              ? Colors.green.withValues(alpha: 0.15)
                              : Colors.orange.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isScanningActive
                                  ? Icons.check_circle
                                  : Icons.info_outline,
                              color: isScanningActive
                                  ? Colors.green
                                  : Colors.orange,
                              size: 16,
                            ),
                            const SizedBox(width: 5),
                            TextFont(
                              text: isScanningActive
                                  ? "Active & Listening"
                                  : "Setup Required",
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              textColor: isScanningActive
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextFont(
                        text: "100% On-Device",
                        fontSize: 12,
                        textColor: getColor(context, "textLight"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFont(
                    text:
                        "Offline Intelligence listens for payment and banking notifications on your device. All parsing runs completely locally without using an API key or sending data online.",
                    fontSize: 13,
                    textColor: getColor(context, "textLight"),
                  ),
                ],
              ),
            ),
          ],
        ),

        // Permission & Status Toggle Card
        SettingsGroupCard(
          title: "Notification Listening Access",
          icon: Icons.notifications_active_rounded,
          children: [
            SettingsContainerSwitch(
              title: "Auto-Detect Bank & Payment Alerts",
              description: isPermissionGranted
                  ? "Notification listener granted. Listening for payment receipts."
                  : "Tap to grant Android notification listener permission.",
              icon: isScanningActive
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_paused_rounded,
              initialValue: isScanningActive,
              onSwitched: (val) async {
                if (val == true) {
                  bool status = await requestReadNotificationPermission(
                      context: context);
                  if (mounted) {
                    setState(() {
                      isPermissionGranted = status;
                    });
                  }
                } else {
                  await updateSettings("notificationScanning", false,
                      updateGlobalState: true);
                  notificationListenerSubscription?.cancel();
                  if (mounted) {
                    setState(() {});
                  }
                }
              },
            ),
            const Divider(height: 1),
            SettingsContainerSwitch(
              title: "Direct Silent Auto-Insert",
              description: appStateSettings["autoInsertNotificationsDirectly"] == true
                  ? "Directly record detected transactions silently without showing review prompt"
                  : "Prompt review dialog when a new transaction is detected",
              icon: Icons.flash_on_rounded,
              initialValue: appStateSettings["autoInsertNotificationsDirectly"] ?? false,
              onSwitched: (val) {
                updateSettings("autoInsertNotificationsDirectly", val,
                    updateGlobalState: true);
              },
            ),
            const Divider(height: 1),
            SettingsContainerSwitch(
              title: "Local NLP Parsing Engine",
              description:
                  "Extract title, amount, and merchant using smart regex rules",
              icon: Icons.bolt_rounded,
              initialValue: appStateSettings["localNlpParsing"] ?? true,
              onSwitched: (val) {
                updateSettings("localNlpParsing", val,
                    updateGlobalState: true);
              },
            ),
            const Divider(height: 1),
            SettingsContainer(
              title: "App Filter / Whitelist",
              description: (appStateSettings["notificationAllowedPackages"] ?? "")
                      .toString()
                      .trim()
                      .isNotEmpty
                  ? "Filtering active (${(appStateSettings["notificationAllowedPackages"] as String).split(',').where((e) => e.trim().isNotEmpty).length} selected)"
                  : "All apps and SMS (tap to select specific apps)",
              icon: Icons.filter_list_rounded,
              onTap: () {
                _openAppFilterBottomSheet(context);
              },
            ),
            const Divider(height: 1),
            SettingsContainerSwitch(
              title: "Real-Time Background Monitor",
              description: appStateSettings["persistentBackgroundListener"] == true
                  ? "Real-time mode: Keeps a persistent background service running for instant alerts & DB updates (uses more battery)"
                  : "Battery Saver mode: Native OS listener silently queues alerts & syncs everything when you open Xpenzi",
              icon: Icons.shield_outlined,
              initialValue: appStateSettings["persistentBackgroundListener"] ?? false,
              onSwitched: (val) async {
                await updateSettings("persistentBackgroundListener", val,
                    updateGlobalState: true);
                await updatePersistentBackgroundServiceNotification();
                if (mounted) setState(() {});
              },
            ),
            const Divider(height: 1),
            SettingsContainer(
              title: "Battery Optimization Settings",
              description: isBatteryUnrestricted
                  ? "Active • Unrestricted background running enabled"
                  : "Ensure Android doesn't put background listener to sleep",
              afterWidget: isCheckingPermission
                  ? null
                  : Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: isBatteryUnrestricted
                            ? getColor(context, "incomeAmount")
                                .withValues(alpha: 0.15)
                            : Theme.of(context)
                                .colorScheme
                                .outline
                                .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: TextFont(
                        text: isBatteryUnrestricted ? "Active" : "Off",
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        textColor: isBatteryUnrestricted
                            ? getColor(context, "incomeAmount")
                            : getColor(context, "textLight"),
                      ),
                    ),
              icon: Icons.battery_charging_full_rounded,
              onTap: () async {
                if (isBatteryUnrestricted) {
                  openPopup(
                    context,
                    title: "Unrestricted Battery Active",
                    icon: Icons.check_circle_rounded,
                    description:
                        "Battery optimization exemption is already active so Xpenzi can reliably capture alerts in the background.\n\nDo you want to open Android battery settings to manage or disable this exemption?",
                    onSubmitLabel: "Manage / Disable",
                    onCancelLabel: "Keep Active",
                    onSubmit: () async {
                      popRoute(context);
                      await openBatteryOptimizationSettingsInTask(
                          directRequest: false);
                    },
                    onCancel: () {
                      popRoute(context);
                    },
                  );
                } else {
                  await promptBatteryOptimizationPopup(context);
                  _checkPermission();
                }
              },
            ),
            const Divider(height: 1),
            SettingsContainerOpenPage(
              title: "AI Fallback Intelligence",
              description: aiManager.isConfigured()
                  ? "${aiManager.activeProvider.providerType.displayName} configured for fallback parsing"
                  : "Parse unformatted alerts using your chosen AI provider",
              icon: Icons.auto_awesome_rounded,
              openPage: const AiSettingsPage(),
            ),
          ],
        ),

        // Custom Templates & Presets Section
        SettingsGroupCard(
          title: "Parsing Templates",
          icon: Icons.pattern_rounded,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextFont(
                      text:
                          "Templates teach Xpenzi how to parse different bank formats and match categories.",
                      fontSize: 12.5,
                      textColor: getColor(context, "textLight"),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Button(
                    label: "Load Defaults",
                    icon: Icons.download_rounded,
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 12, vertical: 8),
                    fontSize: 12,
                    onTap: _loadDefaultTemplates,
                  ),
                ],
              ),
            ),
            StreamBuilder<List<ScannerTemplate>>(
              stream: database.watchAllScannerTemplates(),
              builder: (context, snapshot) {
                if (snapshot.hasData && snapshot.data!.isNotEmpty) {
                  return Column(
                    children: [
                      for (ScannerTemplate tmpl in snapshot.data!)
                        ScannerTemplateEntry(
                          messagesList: recentCapturedNotifications,
                          scannerTemplate: tmpl,
                        ),
                    ],
                  );
                }
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: StatusBox(
                    title: "No Templates Configured",
                    description:
                        "Tap 'Load Defaults' above or add a custom template below.",
                    icon: Icons.info_outline_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                );
              },
            ),
            OpenContainerNavigation(
              openPage: AddEmailTemplate(
                messagesList: recentCapturedNotifications,
              ),
              borderRadius: 15,
              button: (openContainer) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 6),
                  child: Button(
                    label: "Add Custom Template",
                    icon: Icons.add_rounded,
                    onTap: openContainer,
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
          ],
        ),

        // Diagnostic & Service Control Card
        SettingsGroupCard(
          title: "Service Control & Force Re-Scan",
          icon: Icons.sync_rounded,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                    text:
                        "If Android froze the background listener or a notification arrived while the app was closed, use the actions below to immediately re-initialize the OS event stream or pull notifications.",
                    fontSize: 13,
                    textColor: getColor(context, "textLight"),
                  ),
                  const SizedBox(height: 12),
                  Column(
                    children: [
                      Button(
                        label: "Re-bind OS Listener",
                        icon: Icons.sync_rounded,
                        padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16, vertical: 12),
                        onTap: () async {
                          initNotificationScanning();
                          await _checkPermission();
                          if (mounted) {
                            openSnackbar(
                              SnackbarMessage(
                                title: "OS Listener Re-bound",
                                description: isScanningActive
                                    ? "Real-time notification stream is active and listening"
                                    : "Notification access permission required",
                                icon: Icons.check_circle_rounded,
                              ),
                            );
                            setState(() {});
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Button(
                        label: "Test SMS Parser",
                        icon: Icons.science_rounded,
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        textColor: Theme.of(context)
                            .colorScheme
                            .onSecondaryContainer,
                        padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16, vertical: 12),
                        onTap: () {
                          TextEditingController testCtrl = TextEditingController();
                          String? testResult;
                          bool isError = false;

                          openBottomSheet(
                            context,
                            StatefulBuilder(
                              builder: (context, setModalState) {
                                  return Padding(
                                    padding: EdgeInsets.only(
                                      left: 20,
                                      right: 20,
                                      top: 18,
                                      bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.biotech_rounded,
                                              color: Theme.of(context).colorScheme.primary,
                                              size: 24,
                                            ),
                                            const SizedBox(width: 10),
                                            const TextFont(
                                              text: "Test SMS & Reminder Parser",
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        TextFont(
                                          text: "Paste any bank SMS, bill reminder, or transaction alert to test local parsing accuracy.",
                                          fontSize: 13,
                                          textColor: getColor(context, "textLight"),
                                        ),
                                        const SizedBox(height: 14),
                                        TextField(
                                          controller: testCtrl,
                                          maxLines: 4,
                                          decoration: InputDecoration(
                                            hintText: "e.g. Your electricity bill of Rs. 850 is due on 20-Sep. Pay now.\nOR\nRs. 450 debited from A/c XX1234 at SWIGGY on 13-Sep.",
                                            hintStyle: TextStyle(fontSize: 12, color: getColor(context, "textLight")),
                                            filled: true,
                                            fillColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: BorderSide.none,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Button(
                                          label: "Run Accuracy Test",
                                          icon: Icons.play_arrow_rounded,
                                          onTap: () async {
                                            String sample = testCtrl.text.trim();
                                            if (sample.isEmpty) return;

                                            bool isReminder = isPaymentReminderOrPendingNotice(sample);
                                            if (isReminder) {
                                              setModalState(() {
                                                isError = false;
                                                testResult = "⚠️ Filtered: Detected as Payment Reminder / Due-Date Notice.\nNo expense created (accurate!).";
                                              });
                                              return;
                                            }

                                            LocalNlpParsedTransaction? parsed = await parseTransactionFromNotificationText(sample, context);
                                            setModalState(() {
                                              if (parsed != null) {
                                                isError = false;
                                                testResult = "✅ Captured Transaction!\n• Title: ${parsed.title}\n• Amount: ${parsed.amount.toStringAsFixed(2)}\n• Type: ${parsed.income ? 'Income' : 'Expense'}\n• Category: ${parsed.category?.name ?? 'Default'}";
                                              } else {
                                                isError = true;
                                                testResult = "ℹ️ Ignored: Not recognized as an actual completed debit/credit transaction.";
                                              }
                                            });
                                          },
                                        ),
                                        if (testResult != null) ...[
                                          const SizedBox(height: 14),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: (isError
                                                      ? Colors.orange
                                                      : (testResult!.contains("Filtered") ? Colors.blue : Colors.green))
                                                  .withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(
                                                color: (isError
                                                        ? Colors.orange
                                                        : (testResult!.contains("Filtered") ? Colors.blue : Colors.green))
                                                    .withValues(alpha: 0.35),
                                              ),
                                            ),
                                            child: TextFont(
                                              text: testResult!,
                                              fontSize: 13,
                                              maxLines: 8,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Captured Notifications Raw Log Inspector
        SettingsGroupCard(
          title: "Captured Notification Logs",
          icon: Icons.history_rounded,
          children: [
              SettingsContainerDropdown(
                title: "Log Retention Limit",
                description: "Maximum recent raw notifications kept in memory",
                icon: Icons.filter_list_rounded,
                initial: (appStateSettings["notificationLogRetentionCount"] ?? "50").toString(),
                items: const ["20", "50", "100", "200"],
                onChanged: (val) {
                  updateSettings("notificationLogRetentionCount", val, updateGlobalState: true);
                  int max = int.tryParse(val) ?? 50;
                  if (recentCapturedNotifications.length > max) {
                    setState(() {
                      recentCapturedNotifications.removeRange(max, recentCapturedNotifications.length);
                    });
                  } else {
                    setState(() {});
                  }
                },
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextFont(
                        text:
                            "Shows ${recentCapturedNotifications.length} of max ${appStateSettings["notificationLogRetentionCount"] ?? "50"} notifications intercepted on this device.",
                        fontSize: 12.5,
                        textColor: getColor(context, "textLight"),
                      ),
                    ),
                    if (recentCapturedNotifications.isNotEmpty)
                      IconButton(
                        tooltip: "Clear Logs",
                        icon: const Icon(Icons.delete_sweep_rounded, size: 20),
                        onPressed: () {
                          setState(() {
                            recentCapturedNotifications.clear();
                          });
                        },
                      ),
                  ],
                ),
              ),
              if (recentCapturedNotifications.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Center(
                    child: TextFont(
                      text: isScanningActive
                          ? "No notifications captured yet. As soon as you receive a transaction SMS or payment push alert, it will appear here."
                          : "Enable notification access above to begin logging incoming alerts.",
                      fontSize: 13,
                      textAlign: TextAlign.center,
                      textColor: getColor(context, "textLight"),
                    ),
                  ),
                )
              else ...[
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _showAllCapturedLogs
                      ? recentCapturedNotifications.length
                      : (recentCapturedNotifications.length > 5
                          ? 5
                          : recentCapturedNotifications.length),
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (context, index) {
                    final log = recentCapturedNotifications[index];
                    final parsed = _parseNotificationLogSummary(log);
                    return Dismissible(
                      key: ValueKey("notif_log_${index}_${log.hashCode}"),
                      direction: DismissDirection.horizontal,
                      onDismissed: (_) {
                        HapticFeedback.lightImpact();
                        setState(() {
                          if (index >= 0 &&
                              index < recentCapturedNotifications.length) {
                            recentCapturedNotifications.removeAt(index);
                          }
                        });
                      },
                      child: Tappable(
                        onTap: () {
                          openPopup(
                            context,
                            title: "Notification Log Details",
                            description: log,
                            onSubmit: () {
                              Clipboard.setData(ClipboardData(text: log));
                              popRoute(context);
                              openSnackbar(
                                SnackbarMessage(
                                  title: "Copied to clipboard",
                                  icon: Icons.copy_rounded,
                                ),
                              );
                            },
                            onSubmitLabel: "Copy Text",
                            onCancel: () => popRoute(context),
                            onCancelLabel: "Close",
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer
                                      .withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.sms_outlined,
                                  color: Theme.of(context).colorScheme.primary,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .secondaryContainer
                                                .withValues(alpha: 0.7),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: TextFont(
                                            text: parsed.appName,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            textColor: Theme.of(context)
                                                .colorScheme
                                                .onSecondaryContainer,
                                          ),
                                        ),
                                        if (parsed.title != parsed.appName) ...[
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextFont(
                                              text: parsed.title,
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    TextFont(
                                      text: parsed.content,
                                      fontSize: 12,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textColor: getColor(context, "textLight"),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: Colors.grey,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (recentCapturedNotifications.length > 5) ...[
                  const Divider(height: 1),
                  Tappable(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _showAllCapturedLogs = !_showAllCapturedLogs;
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextFont(
                            text: _showAllCapturedLogs
                                ? "Show Less"
                                : "Show All (${recentCapturedNotifications.length})",
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            textColor: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _showAllCapturedLogs
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 8),
            ],
          ),
      ],
    );
  }
}
