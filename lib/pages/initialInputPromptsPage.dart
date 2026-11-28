import 'package:budget/colors.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class InitialInputPromptDef {
  final String key;
  final String label;
  final String? subtitle;
  final IconData icon;

  const InitialInputPromptDef({
    required this.key,
    required this.label,
    this.subtitle,
    required this.icon,
  });
}

const List<InitialInputPromptDef> kAllInitialInputPrompts = [
  InitialInputPromptDef(
    key: "title",
    label: "Title",
    icon: Icons.title_rounded,
  ),
  InitialInputPromptDef(
    key: "category",
    label: "Category",
    subtitle: "Skipped if set from title prompt",
    icon: Icons.category_rounded,
  ),
  InitialInputPromptDef(
    key: "amount",
    label: "Amount",
    icon: Icons.calculate_rounded,
  ),
  InitialInputPromptDef(
    key: "date",
    label: "Date",
    icon: Icons.calendar_today_rounded,
  ),
  InitialInputPromptDef(
    key: "time",
    label: "Time",
    icon: Icons.access_time_rounded,
  ),
  InitialInputPromptDef(
    key: "note",
    label: "Note",
    icon: Icons.sticky_note_2_rounded,
  ),
];

InitialInputPromptDef? getPromptDef(String key) {
  for (final p in kAllInitialInputPrompts) {
    if (p.key == key) return p;
  }
  return null;
}

List<String> getActiveInitialInputPrompts() {
  final raw = appStateSettings["initialInputPromptsOrder"];
  if (raw is List) {
    return raw
        .map((e) => e.toString())
        .where((k) => getPromptDef(k) != null)
        .toList();
  }
  if (appStateSettings["askForTransactionTitle"] == false) {
    return [];
  }
  return ["title", "category", "amount"];
}

class InitialInputPromptsPage extends StatefulWidget {
  const InitialInputPromptsPage({super.key});

  @override
  State<InitialInputPromptsPage> createState() =>
      _InitialInputPromptsPageState();
}

class _InitialInputPromptsPageState extends State<InitialInputPromptsPage> {
  late List<String> _activeOrder;
  late bool _addImmediately;

  @override
  void initState() {
    super.initState();
    _activeOrder = List<String>.from(getActiveInitialInputPrompts());
    _addImmediately = appStateSettings["addTransactionImmediately"] ?? true;
  }

  Future<void> _persistOrder() async {
    await updateSettings(
      "initialInputPromptsOrder",
      _activeOrder,
      updateGlobalState: true,
    );
    await updateSettings(
      "askForTransactionTitle",
      _activeOrder.contains("title"),
      updateGlobalState: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inactivePrompts = kAllInitialInputPrompts
        .where((p) => !_activeOrder.contains(p.key))
        .toList();

    final String sequenceSummary = _activeOrder.isEmpty
        ? "No prompts (opens transaction form directly)"
        : _activeOrder
            .asMap()
            .entries
            .map((e) => "${e.key + 1}) ${getPromptDef(e.value)?.label ?? e.value}")
            .join(" > ");

    return PageFramework(
      title: "Initial Input Prompts",
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Container(
            decoration: BoxDecoration(
              color: getColor(context, "lightDarkAccentHeavyLight"),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Center(
                        child: TextFont(
                          text: "Initial Input Prompts",
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFont(
                        text:
                            "Make new transactions faster by customizing which fields you're prompted for. While creating a new transaction, you can exit the prompts at any time by closing the popup to edit the entire transaction.",
                        fontSize: 13.5,
                        maxLines: 8,
                        textColor: getColor(context, "textLight"),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TextFont(
                        text:
                            "When creating a new transaction, you will be prompted for:",
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 4),
                      TextFont(
                        text: sequenceSummary,
                        fontSize: 13,
                        maxLines: 4,
                        textColor: getColor(context, "textLight"),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SettingsContainerSwitch(
                  title: "Add Transaction Immediately",
                  description: "After all prompts complete",
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.playlist_add_outlined
                      : Icons.playlist_add_rounded,
                  initialValue: _addImmediately,
                  onSwitched: (val) async {
                    setState(() => _addImmediately = val);
                    await updateSettings(
                      "addTransactionImmediately",
                      val,
                      updateGlobalState: true,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        if (_activeOrder.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Container(
              decoration: BoxDecoration(
                color: getColor(context, "lightDarkAccentHeavyLight"),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color:
                      theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _activeOrder.length,
                  onReorder: (oldIndex, newIndex) async {
                    HapticFeedback.mediumImpact();
                    if (newIndex > oldIndex) newIndex--;
                    setState(() {
                      final item = _activeOrder.removeAt(oldIndex);
                      _activeOrder.insert(newIndex, item);
                    });
                    await _persistOrder();
                  },
                  itemBuilder: (context, index) {
                    final def = getPromptDef(_activeOrder[index])!;
                    return ListTile(
                      key: ValueKey(def.key),
                      leading: Icon(
                        def.icon,
                        color: theme.colorScheme.primary,
                      ),
                      title: TextFont(
                        text: def.label,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                      subtitle: def.subtitle != null
                          ? TextFont(
                              text: def.subtitle!,
                              fontSize: 12,
                              textColor: getColor(context, "textLight"),
                            )
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tappable(
                            color: Colors.transparent,
                            borderRadius: 16,
                            onTap: () async {
                              HapticFeedback.lightImpact();
                              setState(() {
                                _activeOrder.removeAt(index);
                              });
                              await _persistOrder();
                            },
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.remove_rounded,
                                size: 18,
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          ReorderableDragStartListener(
                            index: index,
                            child: Icon(
                              Icons.drag_handle_rounded,
                              color: getColor(context, "textLight"),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        if (inactivePrompts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Container(
              decoration: BoxDecoration(
                color: getColor(context, "lightDarkAccentHeavyLight"),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color:
                      theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final def in inactivePrompts)
                      ListTile(
                        leading: Icon(
                          def.icon,
                          color: theme.colorScheme.primary.withValues(alpha: 0.75),
                        ),
                        title: TextFont(
                          text: def.label,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                        subtitle: def.subtitle != null
                            ? TextFont(
                                text: def.subtitle!,
                                fontSize: 12,
                                textColor: getColor(context, "textLight"),
                              )
                            : null,
                        trailing: Tappable(
                          color: Colors.transparent,
                          borderRadius: 16,
                          onTap: () async {
                            HapticFeedback.lightImpact();
                            setState(() {
                              _activeOrder.add(def.key);
                            });
                            await _persistOrder();
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.add_rounded,
                              size: 18,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
      ],
    );
  }
}
