import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';

const reportReasons = ['spam', 'harassment', 'impersonation', 'inappropriate', 'other'];

/// Report a user (optionally blocking them at the same time).
Future<void> showReportSheet(BuildContext context, UserSummary user) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReportSheet(user: user),
  );
  if (done == true && context.mounted) showInfo(context, context.tr('report_sent'));
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.user});
  final UserSummary user;
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String _reason = 'spam';
  bool _block = true;
  bool _busy = false;
  final _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      await UserRepository().report(widget.user.id, _reason, details: _details.text.trim(), block: _block);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(context.tr('report_title', {'name': widget.user.fullName}),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final r in reportReasons)
              ChoiceChip(
                label: Text(context.tr('report_$r')),
                selected: _reason == r,
                onSelected: (_) => setState(() => _reason = r),
              ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _details,
            maxLength: 1000,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(labelText: context.tr('report_details')),
          ),
          CheckboxListTile(
            value: _block,
            onChanged: (v) => setState(() => _block = v ?? false),
            title: Text(context.tr('report_and_block')),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: _busy ? null : _send,
            child: Text(context.tr('report')),
          ),
        ]),
      ),
    );
  }
}
