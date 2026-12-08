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

  Widget _dropdown(
    BuildContext context, {
    required String keyName,
    required String label,
    required String? value,
    required List<String> items,
    required ValueChanged<String?>? onChanged,
  }) {
    return DropdownButtonFormField<String>(
      // initialValue + a value-bearing key, the same pattern the
      // product form uses for category levels, so external changes
      // (geocoded match, loaded product) rebuild the field.
      key: ValueKey('$keyName-${value ?? 'none'}-${items.length}'),
      isExpanded: true,
      initialValue: value != null && items.contains(value) ? value : null,
      decoration: InputDecoration(labelText: label),
      items: items
          .map(
            (item) => DropdownMenuItem<String>(
              value: item,
              child: Text(item, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = _options();
    final governorates = options.keys.toList();
    final cities = selection.governorate == null
        ? const <String>[]
        : (options[selection.governorate]?.keys.toList() ?? const []);
    final districts = (selection.governorate == null || selection.city == null)
        ? const <String>[]
        : (options[selection.governorate]?[selection.city] ?? const []);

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
