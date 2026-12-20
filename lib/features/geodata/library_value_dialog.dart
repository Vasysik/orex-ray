import 'package:flutter/material.dart';

import '../../core/geodata/geo_rule.dart';
import '../../shared/l10n/orex_l10n.dart';

class LibraryValueDialog extends StatefulWidget {
  const LibraryValueDialog({
    super.key,
    required this.field,
    required this.existing,
    required this.initial,
  });

  final GeoField field;
  final Iterable<String> existing;
  final String initial;

  @override
  State<LibraryValueDialog> createState() => _LibraryValueDialogState();
}

class _LibraryValueDialogState extends State<LibraryValueDialog> {
  late String _input = widget.initial;
  String _name = '';
  bool _submitted = false;

  @override
  Widget build(BuildContext context) {
    final value = GeoRule.normalize(widget.field, _input);
    final duplicate = value != null && widget.existing.contains(value);

    void submit() {
      if (value == null || duplicate) {
        setState(() => _submitted = true);
        return;
      }
      final name = _name.trim();
      Navigator.pop(
          context, MapEntry(value, name.isEmpty ? _input.trim() : name));
    }

    return AlertDialog(
      scrollable: true,
      title: Text('Add to library'.tr),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            initialValue: _input,
            autofocus: true,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            onChanged: (text) => setState(() => _input = text),
            decoration: InputDecoration(
              labelText: 'Value'.tr,
              helper: value != null && value != _input.trim()
                  ? Text(value, textDirection: TextDirection.ltr)
                  : null,
              hintText: switch (widget.field) {
                GeoField.domain => 'example.org',
                GeoField.ip || GeoField.localNetworks => '192.0.2.0/24',
                GeoField.protocol => GeoRule.protocols.join(' · '),
              },
              errorMaxLines: 3,
              errorText: duplicate
                  ? 'Already in library'.tr
                  : _submitted && value == null
                      ? 'Invalid value'.tr
                      : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: 'Name (optional)'.tr),
            onChanged: (text) => _name = text,
            onSubmitted: (_) => submit(),
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text('Cancel'.tr)),
        FilledButton(onPressed: submit, child: Text('Save'.tr)),
      ],
    );
  }
}
