import 'package:material_ui/material_ui.dart';

import '../data/egypt_locations.dart';

/// Cascading governorate -> city -> district dropdowns, Arabic-first
/// (RTL follows the app locale; labels localise ar/en/fr like the
/// surrounding screens).
///
/// Two modes:
/// - General picker (product form, seller public location): options
///   come from [EgyptLocations.governorates], plus [extraOptions]
///   merged in — the product form passes the active `service_areas`
///   so a delivery district is selectable even before it is added
///   to the dataset.
/// - Restricted picker (delivery address): pass [restrictedOptions]
///   with one selection per active service area; only covered
///   governorates/cities/districts are offered, so the choice can
///   never point outside delivery coverage.
///
/// The district step is optional: it appears only when the chosen
/// city has districts on record, and [allowClear] adds a clear
/// action so an optional location can be removed again.
class EgyptLocationSelector extends StatelessWidget {
  const EgyptLocationSelector({
    super.key,
    required this.selection,
    required this.onChanged,
    this.enabled = true,
    this.allowClear = true,
    this.districtOptional = true,
    this.extraOptions = const [],
    this.restrictedOptions,
    this.helperText,
  });

  final EgyptLocationSelection selection;
  final ValueChanged<EgyptLocationSelection> onChanged;
  final bool enabled;
  final bool allowClear;
  final bool districtOptional;
  final List<EgyptLocationSelection> extraOptions;
  final List<EgyptLocationSelection>? restrictedOptions;
  final String? helperText;

  String _t(BuildContext context, String ar, String en, String fr) {
    final language = Localizations.localeOf(context).languageCode;
    return language == 'ar'
        ? ar
        : language == 'fr'
        ? fr
        : en;
  }

  /// governorate -> city -> districts, insertion-ordered.
  Map<String, Map<String, List<String>>> _options() {
    final options = <String, Map<String, List<String>>>{};
    void add(String? governorate, String? city, String? district) {
      if (governorate == null || governorate.isEmpty) return;
      final cities = options.putIfAbsent(governorate, () => {});
      if (city == null || city.isEmpty) return;
      final districts = cities.putIfAbsent(city, () => []);
      if (district != null &&
          district.isNotEmpty &&
          !districts.contains(district)) {
        districts.add(district);
      }
    }

    if (restrictedOptions != null) {
      for (final option in restrictedOptions!) {
        add(option.governorate, option.city, option.district);
      }
    } else {
      for (final governorate in EgyptLocations.governorates) {
        for (final city in governorate.cities) {
          if (city.districts.isEmpty) {
            add(governorate.nameAr, city.nameAr, null);
          }
          for (final district in city.districts) {
            add(governorate.nameAr, city.nameAr, district);
          }
        }
      }
      for (final option in extraOptions) {
        add(option.governorate, option.city, option.district);
      }
    }
    // A current value that is not in the options (legacy or a
    // just-deactivated area) must still render instead of crashing
    // the dropdown or silently vanishing.
    add(selection.governorate, selection.city, selection.district);
    return options;
  }

  Future<void> _showPicker(
    BuildContext context, {
    required String label,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) async {
    final mediaQuery = MediaQuery.of(context);
    // Keep the picker in the middle of the screen and cap its height.
    // A standard dropdown menu for 27 governorates (or a long city /
    // district list) grows almost the full screen height and covered
    // the product form's publish button. With this cap the list still
    // scrolls, while the action area below the form stays visible.
    final maxHeight = (mediaQuery.size.height * 0.55)
        .clamp(280.0, 520.0)
        .toDouble();
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          key: const ValueKey('egypt-location-picker'),
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(dialogContext).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final isSelected = item == value;
                    return ListTile(
                      title: Text(item, overflow: TextOverflow.ellipsis),
                      trailing: isSelected
                          ? Icon(
                              Icons.check,
                              color: Theme.of(context).colorScheme.primary,
                            )
                          : null,
                      selected: isSelected,
                      onTap: () => Navigator.of(dialogContext).pop(item),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) onChanged(selected);
  }

  Widget _dropdown(
    BuildContext context, {
    required String keyName,
    required String label,
    required String? value,
    required List<String> items,
    required ValueChanged<String?>? onChanged,
  }) {
    final enabled = onChanged != null && items.isNotEmpty;
    final displayValue = value != null && items.contains(value) ? value : null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkWell(
        key: ValueKey('$keyName-${value ?? 'none'}-${items.length}'),
        onTap: enabled
            ? () => _showPicker(
                context,
                label: label,
                value: displayValue,
                items: items,
                onChanged: onChanged,
              )
            : null,
        borderRadius: BorderRadius.circular(4),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          isEmpty: displayValue == null,
          child: Text(
            displayValue ?? '',
            overflow: TextOverflow.ellipsis,
            style: enabled
                ? null
                : TextStyle(color: Theme.of(context).disabledColor),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = _options();
    // Arabic alphabetical order so people can find their
    // governorate/city/district quickly. The definite article ال is
    // ignored while comparing, so القاهرة sorts under ق, not ا.
    int arabicCompare(String a, String b) {
      String key(String value) {
        var result = value.startsWith('ال') ? value.substring(2) : value;
        // Normalize hamza forms so أسوان/الإسكندرية sort as ا.
        result = result
            .replaceAll('أ', 'ا')
            .replaceAll('إ', 'ا')
            .replaceAll('آ', 'ا')
            .replaceAll('ة', 'ه')
            .replaceAll('ى', 'ي');
        return result;
      }
      return key(a).compareTo(key(b));
    }

    final governorates = options.keys.toList()..sort(arabicCompare);
    final cities = selection.governorate == null
        ? const <String>[]
        : ((options[selection.governorate]?.keys.toList() ?? <String>[])
          ..sort(arabicCompare));
    final districts = (selection.governorate == null || selection.city == null)
        ? const <String>[]
        : (List<String>.of(
            options[selection.governorate]?[selection.city] ?? const [])
          ..sort(arabicCompare));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _dropdown(
          context,
          keyName: 'egypt-governorate',
          label: _t(context, 'المحافظة', 'Governorate', 'Gouvernorat'),
          value: selection.governorate,
          items: governorates,
          onChanged: enabled
              ? (value) => onChanged(
                  EgyptLocationSelection(
                    governorate: value,
                    // A single-city governorate (e.g. restricted to
                    // Cairo coverage) preselects its only city.
                    city: value != null && options[value]?.length == 1
                        ? options[value]!.keys.first
                        : null,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 12),
        _dropdown(
          context,
          keyName: 'egypt-city',
          label: _t(context, 'المدينة', 'City', 'Ville'),
          value: selection.city,
          items: cities,
          onChanged: enabled && selection.governorate != null
              ? (value) => onChanged(
                  EgyptLocationSelection(
                    governorate: selection.governorate,
                    city: value,
                  ),
                )
              : null,
        ),
        if (selection.city != null && districts.isNotEmpty) ...[
          const SizedBox(height: 12),
          _dropdown(
            context,
            keyName: 'egypt-district',
            label: _t(
              context,
              'الحي / المنطقة (اختياري)',
              'District / area (optional)',
              'Quartier (facultatif)',
            ),
            value: selection.district,
            items: districts,
            onChanged: enabled
                ? (value) => onChanged(
                    EgyptLocationSelection(
                      governorate: selection.governorate,
                      city: selection.city,
                      district: value,
                    ),
                  )
                : null,
          ),
        ],
        if (helperText != null) ...[
          const SizedBox(height: 8),
          Text(helperText!, style: Theme.of(context).textTheme.bodySmall),
        ],
        if (allowClear && enabled && !selection.isEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => onChanged(EgyptLocationSelection.empty),
              icon: const Icon(Icons.clear, size: 18),
              label: Text(
                _t(context, 'مسح الموقع', 'Clear location', 'Effacer le lieu'),
              ),
            ),
          ),
      ],
    );
  }
}
