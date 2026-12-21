import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';

import '../../core/geodata/geo_rule.dart';
import '../../core/geodata/geodata_controller.dart';
import '../../shared/l10n/orex_l10n.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/orex_confirm_dialog.dart';
import '../../shared/widgets/orex_dropdown.dart';
import 'filter_catalog.dart';
import 'library_value_dialog.dart';

/// The library edits a draft. Applying a selection must not discard manual
/// lines (including incomplete expressions), change their order or re-escape them.
class FilterLibrary extends StatefulWidget {
  const FilterLibrary({
    super.key,
    required this.field,
    required this.controller,
    required this.initial,
    this.rules = const [],
  });

  final GeoField field;
  final GeoDataController controller;
  final String initial;
  final List<GeoRule> rules;

  @override
  State<FilterLibrary> createState() => _FilterLibraryState();
}

class _FilterLibraryState extends State<FilterLibrary> {
  final _selected = <String, String>{};
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  late final _catalog =
      FilterCatalog(widget.field, widget.controller, widget.rules);
  late final _loaded = _load();
  final _picked = <String, FilterOption>{};
  bool _saving = false;
  Map<String, String>? _savedValues;
  String? _saveError;
  int _tab = 0;
  String _query = '';

  Future<void> _load() {
    try {
      _savedValues = widget.controller.libraryValues(widget.field);
    } on FormatException {
      _saveError = 'Could not read library'.tr;
    }
    return _catalog.load(saved: _savedValues ?? const {});
  }

  String _key(String line) =>
      GeoRule.normalize(widget.field, line) ?? line.trim();

  @override
  void initState() {
    super.initState();
    for (final line in widget.initial.split('\n')) {
      if (line.trim().isNotEmpty) _selected[_key(line)] = line;
    }
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Widget _leading(FilterOption row) {
    final region = row.region;
    if (region != null &&
        FlagCode.fromCountryCode(region.toUpperCase()) != null) {
      return CountryFlag.fromCountryCode(
        region.toUpperCase(),
        theme: ImageTheme(width: 28, height: 19, shape: RoundedRectangle(3)),
      );
    }
    return SizedBox(
      width: 28,
      child: Icon(
          switch (widget.field) {
            GeoField.domain => Icons.language_rounded,
            GeoField.ip || GeoField.localNetworks => Icons.lan_outlined,
            GeoField.protocol => Icons.account_tree_outlined,
          },
          size: 21,
          color: OrexPalette.of(context).accent),
    );
  }

  Widget _ranked(List<FilterOption> rows, String other, {int? popularCount}) {
    final split =
        popularCount ?? rows.indexWhere((row) => !_catalog.isPopular(row));
    return _list(rows, headers: {
      if (_query.isEmpty && rows.isNotEmpty && split != 0) ...{
        0: 'Popular'.tr,
        if (split > 0 && split < rows.length) split: other,
      },
    });
  }

  Widget _list(List<FilterOption> source,
      {Map<String, String>? saved, Map<int, String> headers = const {}}) {
    final rows = _query.isEmpty
        ? source
        : source.where((item) => item.matches(_query)).toList();
    final theme = Theme.of(context);
    if (rows.isEmpty && saved == null) {
      return Center(
          child: Text('Nothing found'.tr, style: theme.textTheme.bodyMedium));
    }
    return ListView.separated(
      key: ValueKey((_tab, _query)),
      padding: EdgeInsets.zero,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: saved == null ? rows.length : rows.length + 1,
      separatorBuilder: (context, index) =>
          const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, index) {
        if (saved != null && index == 0) {
          return Column(children: [
            ListTile(
              leading: Icon(Icons.add_rounded,
                  color: OrexPalette.of(context).accent),
              title: Text('Add to library'.tr),
              onTap: _saving ? null : () => _add(saved),
            ),
            if (_saveError != null) Text(_saveError!),
            if (rows.isEmpty && _saveError == null)
              Padding(
                padding: const EdgeInsets.all(16),
                child:
                    Text('Nothing found'.tr, style: theme.textTheme.bodyMedium),
              ),
          ]);
        }
        final row = rows[saved == null ? index : index - 1];
        final key = row.value;
        final label = row.label(Directionality.of(context));
        final tile = CheckboxListTile(
          contentPadding: EdgeInsetsDirectional.only(
              start: 16, end: saved == null ? 12 : 0),
          visualDensity: const VisualDensity(vertical: -2),
          value: _selected.containsKey(key),
          title: Text(label,
              style: theme.textTheme.titleSmall,
              textDirection: label == key || label.startsWith('.')
                  ? TextDirection.ltr
                  : null),
          subtitle: label == key
              ? null
              : Text(key,
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          secondary: saved == null ? _leading(row) : null,
          onChanged: (checked) {
            if (_searchFocus.hasFocus) _searchFocus.unfocus();
            setState(() {
              if (checked == true) {
                _selected[key] = key;
                _picked[key] = row;
              } else {
                _selected.remove(key);
              }
            });
          },
        );
        final header = headers[index];
        if (header != null) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
                  child: Semantics(
                    header: true,
                    child: Text(header,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: OrexPalette.readableText(
                              theme.colorScheme.primary,
                              theme.colorScheme.surface),
                        )),
                  ),
                ),
                tile,
              ]);
        }
        if (saved == null) return tile;
        return Row(children: [
          Expanded(child: tile),
          IconButton(
            tooltip: 'Remove from library'.tr,
            onPressed: _saving ? null : () => _remove(saved, row),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ]);
      },
    );
  }

  Future<void> _save(Map<String, String> next) async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.controller.saveLibraryValues(widget.field, next);
      if (!mounted) return;
      _savedValues = next;
      _catalog.includeSaved(next);
      _search.clear();
      _query = '';
    } catch (_) {
      _saveError = 'Could not save library'.tr;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add(Map<String, String> saved) async {
    _searchFocus.unfocus();
    final result = await showDialog<MapEntry<String, String>>(
      context: context,
      builder: (_) => LibraryValueDialog(
        field: widget.field,
        existing: saved.keys,
        initial: _search.text.trim(),
      ),
    );
    if (!mounted || result == null) return;
    await _save({result.key: result.value, ...saved});
  }

  Future<void> _remove(Map<String, String> saved, FilterOption row) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (_) => OrexConfirmDialog(
        title: 'Remove from library'.tr,
        content: Text(row.value, textDirection: TextDirection.ltr),
        confirmLabel: 'Delete'.tr,
      ),
    );
    if (!mounted || remove != true) return;
    await _save({...saved}..remove(row.value));
  }

  Widget _saved() {
    final saved = _savedValues;
    if (saved == null) return Center(child: Text(_saveError!));
    if (saved.isEmpty && _saveError == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _saving ? null : () => _add(saved),
            icon: const Icon(Icons.add_rounded),
            label: Text('Add to library'.tr),
          ),
        ),
      );
    }
    return _list([
      for (final entry in saved.entries) FilterOption(entry.key, entry.value),
    ], saved: saved);
  }

  late final _tabs = <(String, Widget Function())>[
    ('Popular'.tr, () => _list(_catalog.popular)),
    if (widget.field == GeoField.domain || widget.field == GeoField.ip)
      (
        'Countries'.tr,
        () => _ranked(_catalog.countries, 'Other countries'.tr,
            popularCount: _catalog.popularCountryCount)
      ),
    if (widget.field == GeoField.domain)
      ('Domain zones'.tr, () => _list(_catalog.zones)),
    for (final asset in _catalog.assets)
      if (_catalog.categories[asset]?.isNotEmpty ?? true)
        (
          asset.name,
          () => _catalog.unavailable.contains(asset)
              ? _unavailable()
              : _ranked(_catalog.categories[asset]!, 'Other categories'.tr)
        ),
    ('Custom entries'.tr, _saved),
    (
      'Selected only'.tr,
      () => _list([
            for (final entry in _selected.entries)
              _picked[entry.key] ??
                  _catalog.lookup(entry.key) ??
                  FilterOption(entry.key, entry.value),
          ])
    ),
  ];

  Widget _unavailable() => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
              'Category list unavailable. Enter a value in the editor.'.tr),
        ),
      );

  Widget _content(double width, double inset, bool compact) =>
      FutureBuilder<void>(
        future: _loaded,
        builder: (context, state) {
          if (state.hasError) return _unavailable();
          if (state.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return Column(children: [
            if (!compact) _sources(width, inset),
            if (!compact) const Divider(height: 1),
            Expanded(child: _tabs[_tab].$2()),
          ]);
        },
      );

  Widget _sources(double width, double inset) {
    final theme = Theme.of(context);
    final palette = OrexPalette.of(context);
    final style =
        theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold);
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
        textDirection: Directionality.of(context), textScaler: scaler);
    var requiredWidth = 2 * (inset - 8);
    for (final tab in _tabs) {
      painter.text = TextSpan(text: tab.$1, style: style);
      painter.layout();
      requiredWidth += painter.width.ceil() + 24;
      if (requiredWidth > width) break;
    }
    painter.dispose();
    if (requiredWidth > width) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: OrexDropdown<int>(
          value: _tab,
          isExpanded: true,
          selectedItemBuilder: (context) => [
            for (final tab in _tabs)
              Container(
                constraints:
                    const BoxConstraints(minHeight: kMinInteractiveDimension),
                alignment: AlignmentDirectional.centerStart,
                child:
                    Text(tab.$1, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          items: [
            for (var i = 0; i < _tabs.length; i++)
              DropdownMenuItem(value: i, child: Text(_tabs[i].$1)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _tab = value);
          },
        ),
      );
    }
    return DefaultTabController(
      initialIndex: _tab,
      length: _tabs.length,
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        padding: EdgeInsets.symmetric(horizontal: inset - 8),
        dividerHeight: 0,
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorPadding: const EdgeInsets.symmetric(vertical: 5),
        indicator: BoxDecoration(
          color: palette.accent.withValues(alpha: 0.20),
          borderRadius: BorderRadius.circular(20),
        ),
        labelPadding: const EdgeInsets.symmetric(horizontal: 12),
        labelColor: OrexPalette.readableText(
          palette.text,
          Color.alphaBlend(
              palette.accent.withValues(alpha: 0.20), palette.surface),
        ),
        labelStyle: style,
        unselectedLabelStyle: theme.textTheme.labelMedium,
        unselectedLabelColor: theme.colorScheme.onSurface,
        onTap: (tab) => setState(() => _tab = tab),
        tabs: [
          for (final tab in _tabs) Tab(text: tab.$1),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Dialog(
      constraints: const BoxConstraints(maxWidth: 568, maxHeight: 620),
      child: LayoutBuilder(builder: (context, constraints) {
        final short = constraints.maxHeight < 340;
        final compact = constraints.maxHeight < 220;
        final inset = constraints.maxWidth < 400 ? 16.0 : 24.0;
        return Column(children: [
          if (!short && !keyboard)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 20, inset, 14),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('Filter library'.tr,
                    style: theme.textTheme.headlineSmall),
              ),
            ),
          Padding(
            key: const ValueKey('library-search'),
            padding: short
                ? const EdgeInsets.symmetric(horizontal: 8)
                : EdgeInsets.fromLTRB(inset, keyboard ? 12 : 0, inset, 8),
            child: TextField(
              controller: _search,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search categories'.tr,
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        tooltip: MaterialLocalizations.of(context)
                            .clearButtonTooltip,
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListTileTheme(
              data: ListTileTheme.of(context).copyWith(
                minLeadingWidth: 28,
                minTileHeight: 64,
                horizontalTitleGap: 12,
                minVerticalPadding: 6,
              ),
              child: _content(constraints.maxWidth, inset, compact),
            ),
          ),
          if (!short || (!keyboard && constraints.maxHeight >= 168)) ...[
            const Divider(height: 1),
            Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: inset, vertical: short ? 4 : 12),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Cancel'.tr)),
                  FilledButton(
                    onPressed: () =>
                        Navigator.pop(context, _selected.values.join('\n')),
                    child: Text('Apply ({})'.trf([_selected.length])),
                  ),
                ],
              ),
            ),
          ],
        ]);
      }),
    );
  }
}
