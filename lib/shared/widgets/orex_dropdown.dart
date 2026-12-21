import 'package:flutter/material.dart';

import '../theme/orex_palette.dart';

class OrexDropdown<T> extends StatelessWidget {
  const OrexDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.isExpanded = false,
    this.selectedItemBuilder,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;
  final DropdownButtonBuilder? selectedItemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = OrexPalette.of(context);
    return DropdownButton<T>(
      value: value,
      isExpanded: isExpanded,
      itemHeight: isExpanded ? null : kMinInteractiveDimension,
      selectedItemBuilder: selectedItemBuilder,
      items: items,
      onChanged: onChanged,
      dropdownColor: palette.surface,
      style: theme.textTheme.bodyMedium?.copyWith(color: palette.text),
      underline: const SizedBox.shrink(),
    );
  }
}
