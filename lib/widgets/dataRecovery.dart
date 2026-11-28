import 'dart:io';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/syncClient.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/exportCSV.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/importDB.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<Directory> _getLocalBackupsDir() async {
  final appDir = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(appDir.path, 'local_backups'));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

Future<List<FileSystemEntity>> _listLocalBackups() async {
  if (kIsWeb) return [];
  final dir = await _getLocalBackupsDir();
  final entities = await dir.list().toList();
  final files = entities.whereType<File>().where((f) {
    final name = p.basename(f.path).toLowerCase();
    return name.endsWith('.sql') || name.endsWith('.sqlite');
  }).toList();

  final stats = <String, DateTime>{};
  for (final f in files) {
    try {
      stats[f.path] = (await f.stat()).modified;
    } catch (_) {
      stats[f.path] = DateTime.fromMillisecondsSinceEpoch(0);
    }
  }
  files.sort((a, b) => stats[b.path]!.compareTo(stats[a.path]!));
  return files;
}

Future<void> _pruneOldBackups(int limit) async {
  final files = await _listLocalBackups();
  if (files.length <= limit) return;
  for (int i = limit; i < files.length; i++) {
    try {
      await files[i].delete();
    } catch (_) {}
  }
}

Future<File?> createLocalRecoveryBackup() async {
  if (kIsWeb) return null;
  try {
    await backupSettings();
  } catch (_) {}

  final DBFileInfo currentDBFileInfo = await getCurrentDBFileInfo();
  final List<int> dataStore = [];
  await for (final data in currentDBFileInfo.mediaStream) {
    dataStore.addAll(data);
  }

  final dir = await _getLocalBackupsDir();
  final stamp = cleanFileNameString(DateTime.now().toIso8601String());
  final filePath = p.join(dir.path, 'xpenzi-backup-$stamp.sqlite');
  final file = File(filePath);
  await file.writeAsBytes(dataStore, flush: true);

  await updateSettings(
    "lastLocalBackup",
    DateTime.now().toIso8601String(),
    updateGlobalState: false,
  );
  final int limit =
      int.tryParse(appStateSettings["localBackupLimit"].toString()) ?? 4;
  await _pruneOldBackups(limit);
  return file;
}

Future<void> performAutoLocalBackupIfNeeded() async {
  if (kIsWeb) return;
  if (appStateSettings["autoLocalBackups"] != true) return;
  try {
    final int freqDays =
        int.tryParse(appStateSettings["autoLocalBackupsFrequency"].toString()) ??
            2;
    final String? lastStr = appStateSettings["lastLocalBackup"]?.toString();
    final DateTime? lastBackup =
        lastStr != null ? DateTime.tryParse(lastStr) : null;
    if (lastBackup == null ||
        DateTime.now().difference(lastBackup).inDays >= freqDays) {
      await createLocalRecoveryBackup();
    }
  } catch (e) {
    debugPrint("Auto local backup error: $e");
  }
}

Future<void> openDataRecoveryPopup(BuildContext context) async {
  await openBottomSheet(
    context,
    PopupFramework(
      title: "Data Recovery",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: getColor(context, "lightDarkAccentHeavyLight"),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Theme.of(context)
                    .colorScheme
                    .outlineVariant
                    .withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      appStateSettings["outlinedIcons"]
                          ? Icons.info_outline
                          : Icons.info_outline_rounded,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    const TextFont(
                      text: "About",
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFont(
                  text:
                      "Automatically creates periodic local backups to protect against accidental data loss. Backups are removed if the app is uninstalled. It's still recommended to periodically export separate backups.",
                  fontSize: 13.5,
                  maxLines: 10,
                  textColor: getColor(context, "textLight"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _RecoveryActionCard(
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.upload_file_outlined
                      : Icons.upload_file_rounded,
                  label: "Backup",
                  onTap: () async {
                    await openLoadingPopupTryCatch(
                      () async => await createLocalRecoveryBackup(),
                      onSuccess: (file) {
                        if (file != null) {
                          openSnackbar(
                            SnackbarMessage(
                              title: "Backup Created",
                              description: p.basename(file.path),
                              icon: Icons.check_circle_outline_rounded,
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RecoveryActionCard(
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.sim_card_download_outlined
                      : Icons.sim_card_download_rounded,
                  label: "Restore",
                  onTap: () async {
                    await importDB(context);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _RecoveryActionCard(
            icon: appStateSettings["outlinedIcons"]
                ? Icons.folder_outlined
                : Icons.folder_rounded,
            label: "Manage Backups",
            onTap: () {
              openBottomSheet(
                context,
                fullSnap: true,
                const ManageLocalBackupsPopup(),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _RecoveryActionCard extends StatelessWidget {
  const _RecoveryActionCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: getColor(context, "lightDarkAccentHeavyLight"),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context)
              .colorScheme
              .outlineVariant
              .withValues(alpha: 0.35),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Tappable(
          color: Colors.transparent,
          borderRadius: 16,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 28,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 8),
                TextFont(
                  text: label,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ManageLocalBackupsPopup extends StatefulWidget {
  const ManageLocalBackupsPopup({super.key});

  @override
  State<ManageLocalBackupsPopup> createState() =>
      _ManageLocalBackupsPopupState();
}

class _ManageLocalBackupsPopupState extends State<ManageLocalBackupsPopup> {
  List<FileSystemEntity> _files = [];
  int _totalBytes = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshList();
  }

  Future<void> _refreshList() async {
    final files = await _listLocalBackups();
    int total = 0;
    for (final f in files) {
      try {
        total += await (f as File).length();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _files = files;
        _totalBytes = total;
        _loading = false;
      });
    }
  }

  Future<void> _restoreFile(File file) async {
    final confirmed = await openPopup(
      context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.warning_outlined
          : Icons.warning_rounded,
      title: "data-overwrite-warning".tr(),
      description: "data-overwrite-warning-description".tr(),
      onCancel: () => popRoute(context, false),
      onCancelLabel: "cancel".tr(),
      onSubmit: () => popRoute(context, true),
      onSubmitLabel: "ok".tr(),
    );
    if (confirmed != true) return;

    await openLoadingPopupTryCatch(
      () async {
        await cancelAndPreventSyncOperation();
        final bytes = await file.readAsBytes();
        await overwriteDefaultDB(bytes);
        await resetLanguageToSystem(context);
        await updateSettings(
          "databaseJustImported",
          true,
          pagesNeedingRefresh: [],
          updateGlobalState: false,
        );
        return true;
      },
      onSuccess: (ok) async {
        if (ok == true && mounted) {
          await performInAppRestart(context);
        }
      },
    );
  }

  Future<void> _deleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
      await _refreshList();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final double totalMb = _totalBytes / (1024 * 1024);
    final int freqDays =
        int.tryParse(appStateSettings["autoLocalBackupsFrequency"].toString()) ??
            2;
    final int limitCount =
        int.tryParse(appStateSettings["localBackupLimit"].toString()) ?? 4;

    return PopupFramework(
      title: "Backups",
      subtitle:
          "${_files.length} ${_files.length == 1 ? 'backup' : 'backups'}, ${totalMb.toStringAsFixed(2)} MB",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsContainerSwitch(
            title: "Automatic Backups",
            icon: appStateSettings["outlinedIcons"]
                ? Icons.create_new_folder_outlined
                : Icons.create_new_folder_rounded,
            initialValue: appStateSettings["autoLocalBackups"] ?? true,
            onSwitched: (val) async {
              await updateSettings("autoLocalBackups", val,
                  updateGlobalState: false);
            },
          ),
          SettingsContainerDropdown(
            title: "Backup Frequency",
            icon: appStateSettings["outlinedIcons"]
                ? Icons.event_repeat_outlined
                : Icons.event_repeat_rounded,
            initial: "$freqDays",
            items: const ["1", "2", "3", "7", "14", "30"],
            onChanged: (val) async {
              final int days = int.tryParse(val) ?? 2;
              await updateSettings("autoLocalBackupsFrequency", days,
                  updateGlobalState: false);
            },
            getLabel: (item) => "$item ${item == '1' ? 'day' : 'days'}",
          ),
          SettingsContainerDropdown(
            title: "Backup Limit",
            icon: appStateSettings["outlinedIcons"]
                ? Icons.file_copy_outlined
                : Icons.file_copy_rounded,
            initial: "$limitCount",
            items: const ["2", "4", "8", "15", "20"],
            onChanged: (val) async {
              final int limit = int.tryParse(val) ?? 4;
              await updateSettings("localBackupLimit", limit,
                  updateGlobalState: false);
              await _pruneOldBackups(limit);
              await _refreshList();
            },
            getLabel: (item) => "$item backups",
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_files.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: TextFont(
                  text: "No local backups yet",
                  fontSize: 14,
                  textColor: getColor(context, "textLight"),
                ),
              ),
            )
          else
            for (final entity in _files)
              _LocalBackupRow(
                file: entity as File,
                onRestore: () => _restoreFile(entity),
                onDelete: () => _deleteFile(entity),
              ),
        ],
      ),
    );
  }
}

class _LocalBackupRow extends StatelessWidget {
  const _LocalBackupRow({
    required this.file,
    required this.onRestore,
    required this.onDelete,
  });

  final File file;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final stat = file.statSync();
    final name = p.basename(file.path);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Theme.of(context)
                .colorScheme
                .outlineVariant
                .withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            Icon(
              appStateSettings["outlinedIcons"]
                  ? Icons.description_outlined
                  : Icons.description_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                    text: getTimeAgo(stat.modified),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    maxLines: 1,
                  ),
                  TextFont(
                    text: name,
                    fontSize: 12.5,
                    textColor: getColor(context, "textLight"),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ButtonIcon(
              onTap: onRestore,
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.download_outlined
                  : Icons.download_rounded,
            ),
            const SizedBox(width: 6),
            ButtonIcon(
              onTap: onDelete,
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.close_outlined
                  : Icons.close_rounded,
            ),
          ],
        ),
      ),
    );
  }
}
