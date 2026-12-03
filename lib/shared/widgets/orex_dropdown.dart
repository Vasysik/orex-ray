import 'package:flutter/material.dart';

import '../theme/orex_palette.dart';

class OrexDropdown<T> extends StatelessWidget {
  const OrexDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = OrexPalette.of(context);
    return DropdownButton<T>(
      value: value,
      items: items,
      onChanged: onChanged,
      dropdownColor: palette.surface,
      style: theme.textTheme.bodyMedium?.copyWith(color: palette.text),
      underline: const SizedBox.shrink(),
    );
  }
}
