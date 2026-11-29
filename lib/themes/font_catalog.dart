/// Font families bundled with Freenote. All are SIL OFL 1.1; each family's
/// license is checked in next to its files under `assets/fonts/<Family>/`.
const List<String> kBundledFonts = [
  'Inter',
  'Source Serif 4',
  'Plus Jakarta Sans',
  'Playfair Display',
  'JetBrains Mono',
];

/// The family used when a requested one is not bundled.
const String kFallbackFontFamily = 'Inter';

/// Whether [family] is one of [kBundledFonts].
bool isBundledFont(String family) => kBundledFonts.contains(family);

/// [family] when it is bundled, otherwise [kFallbackFontFamily].
String fallbackFontFamily(String? family) =>
    family != null && isBundledFont(family) ? family : kFallbackFontFamily;
