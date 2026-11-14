/// Habit colours in the Habit app are game-style rarity tiers.
/// The tier is read from the colour's hue; the UI shows it in neutral tones.
enum Rarity {
  common('Common'),
  uncommon('Uncommon'),
  rare('Rare'),
  epic('Epic'),
  legendary('Legendary'),
  mythic('Mythic');

  const Rarity(this.label);
  final String label;

  /// 1..6, used for pips and glow strength.
  int get level => index + 1;

  /// Canonical colour stored for habits created in the dashboard.
  int get argb => const [0xFFB0BEC5, 0xFF41E1B8, 0xFF1475F6, 0xFF8800FF, 0xFFFFB900, 0xFFF03752][index];
}

/// green/teal = uncommon, blue = rare, purple = epic, gold/orange = legendary,
/// red = mythic, low saturation = common.
Rarity rarityOf(int argb) {
  final r = ((argb >> 16) & 0xFF) / 255, g = ((argb >> 8) & 0xFF) / 255, b = (argb & 0xFF) / 255;
  final mx = [r, g, b].reduce((a, c) => a > c ? a : c);
  final mn = [r, g, b].reduce((a, c) => a < c ? a : c);
  final d = mx - mn;
  if (mx == 0 || d / mx < 0.2) return Rarity.common;
  double h;
  if (mx == r) {
    h = 60 * (((g - b) / d) % 6);
  } else if (mx == g) {
    h = 60 * (((b - r) / d) + 2);
  } else {
    h = 60 * (((r - g) / d) + 4);
  }
  if (h < 0) h += 360;
  if (h >= 25 && h < 70) return Rarity.legendary;
  if (h >= 70 && h < 200) return Rarity.uncommon;
  if (h >= 200 && h < 250) return Rarity.rare;
  if (h >= 250 && h < 320) return Rarity.epic;
  return Rarity.mythic;
}
