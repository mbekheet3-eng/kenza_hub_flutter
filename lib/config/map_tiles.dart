/// Map tile source. Stadia Maps when a key is supplied at build time
/// (--dart-define=STADIA_API_KEY=..., from the STADIA_API_KEY build
/// secret — never committed, the repo is public); otherwise the
/// public OpenStreetMap tiles as a fallback.
class MapTiles {
  static const String _stadiaKey =
      String.fromEnvironment('STADIA_API_KEY');

  static bool get usesStadia => _stadiaKey.isNotEmpty;

  static String get stadiaUrlTemplate =>
      'https://tiles.stadiamaps.com/tiles/alidade_smooth/{z}/{x}/{y}.png?api_key=$_stadiaKey';

  static const String osmUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  static String get urlTemplate =>
      usesStadia ? stadiaUrlTemplate : osmUrlTemplate;

  static String get attribution => usesStadia
      ? '© Stadia Maps © OpenMapTiles © OpenStreetMap contributors'
      : '© OpenStreetMap contributors';
}
