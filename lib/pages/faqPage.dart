import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_markdown/flutter_markdown.dart';

class _FaqItem {
  final String question;
  final String answerMarkdown;

  const _FaqItem({
    required this.question,
    required this.answerMarkdown,
  });
}

class _FaqGroup {
  final String title;
  final List<_FaqItem> items;
  final String? bodyMarkdown;

  const _FaqGroup({
    required this.title,
    required this.items,
    this.bodyMarkdown,
  });
}

class FAQPage extends StatefulWidget {
  const FAQPage({super.key});

  @override
  State<FAQPage> createState() => _FAQPageState();
}

class _FAQPageState extends State<FAQPage> {
  bool _isLoading = true;
  String? _error;
  String _introMarkdown = "";
  List<_FaqGroup> _groups = [];

  @override
  void initState() {
    super.initState();
    _loadFAQ();
  }

  Future<void> _loadFAQ() async {
    try {
      final String content = await rootBundle.loadString('assets/faq.md');
      final parsed = _parseFaqMarkdown(content);
      if (mounted) {
        setState(() {
          _introMarkdown = parsed.$1;
          _groups = parsed.$2;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "Failed to load FAQ content.";
          _isLoading = false;
        });
      }
    }
  }

  (String, List<_FaqGroup>) _parseFaqMarkdown(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final StringBuffer introBuf = StringBuffer();
    final List<_FaqGroup> groups = [];

    String? currentGroupTitle;
    final List<_FaqItem> currentItems = [];
    final StringBuffer currentGroupBody = StringBuffer();

    String? currentQuestion;
    final StringBuffer currentAnswer = StringBuffer();

    void flushQuestion() {
      if (currentQuestion != null) {
        currentItems.add(
          _FaqItem(
            question: currentQuestion!.trim(),
            answerMarkdown: currentAnswer.toString().trim(),
          ),
        );
        currentQuestion = null;
        currentAnswer.clear();
      }
    }

    void flushGroup() {
      flushQuestion();
      if (currentGroupTitle != null) {
        final body = currentGroupBody.toString().trim();
        groups.add(
          _FaqGroup(
            title: currentGroupTitle!.trim(),
            items: List.unmodifiable(currentItems),
            bodyMarkdown: body.isEmpty ? null : body,
          ),
        );
        currentGroupTitle = null;
        currentItems.clear();
        currentGroupBody.clear();
      }
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed == '---') continue;

      if (line.startsWith('## ')) {
        flushGroup();
        currentGroupTitle = line.substring(3).trim();
      } else if (line.startsWith('### ') && currentGroupTitle != null) {
        flushQuestion();
        currentQuestion = line.substring(4).trim();
      } else if (currentGroupTitle == null) {
        // Skip the top-level # title since PageFramework already shows it
        if (!line.startsWith('# ')) {
          introBuf.writeln(line);
        }
      } else if (currentQuestion != null) {
        currentAnswer.writeln(line);
      } else {
        currentGroupBody.writeln(line);
      }
    }

    flushGroup();
    return (introBuf.toString().trim(), groups);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return PageFramework(
      title: "guide-and-faq".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: TextFont(text: _error!, fontSize: 15),
          )
        else ...[
          if (_introMarkdown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: MarkdownBody(
                data: _introMarkdown,
                selectable: true,
                styleSheet: MarkdownStyleSheet(
                  p: theme.textTheme.bodyMedium?.copyWith(
                    color: getColor(context, "textLight"),
                    height: 1.45,
                  ),
                ),
              ),
            ),
          for (int gIdx = 0; gIdx < _groups.length; gIdx++)
            _buildGroupSection(context, theme, _groups[gIdx], gIdx == 0),
          SizedBox(height: 24 + bottomPadding),
        ],
      ],
    );
  }

  Widget _buildGroupSection(
    BuildContext context,
    ThemeData theme,
    _FaqGroup group,
    bool initiallyExpanded,
  ) {
    final cardColor = getColor(context, "lightDarkAccentHeavyLight");

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextFont(
                    text: group.title,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    maxLines: 2,
                  ),
                ),
                if (group.items.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: TextFont(
                      text: "${group.items.length}",
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      textColor: theme.colorScheme.primary,
                    ),
                  ),
              ],
            ),
          ),
          if (group.items.isNotEmpty)
            for (int i = 0; i < group.items.length; i++)
              _buildAccordionCard(
                context: context,
                theme: theme,
                cardColor: cardColor,
                title: group.items[i].question,
                markdownBody: group.items[i].answerMarkdown,
                initiallyExpanded: initiallyExpanded && i == 0,
              )
          else if (group.bodyMarkdown != null)
            _buildAccordionCard(
              context: context,
              theme: theme,
              cardColor: cardColor,
              title: group.title,
              markdownBody: group.bodyMarkdown!,
              initiallyExpanded: false,
            ),
        ],
      ),
    );
  }

  Widget _buildAccordionCard({
    required BuildContext context,
    required ThemeData theme,
    required Color cardColor,
    required String title,
    required String markdownBody,
    required bool initiallyExpanded,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: initiallyExpanded,
              tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: TextFont(
                text: title,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                maxLines: 3,
              ),
              children: [
                MarkdownBody(
                  data: markdownBody,
                  selectable: true,
                  onTapLink: (text, href, title) {
                    if (href != null && href.isNotEmpty) {
                      openUrl(href);
                    }
                  },
                  styleSheet: MarkdownStyleSheet(
                    p: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                    listBullet: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
