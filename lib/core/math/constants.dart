import 'dart:math' as math;

/// Physical constants library (spec §2.2-A: `0` SHIFT `const`).
class PhysicalConstant {
  const PhysicalConstant(this.symbol, this.name, this.value, this.unit);
  final String symbol;
  final String name;
  final double value;
  final String unit;
}

const List<PhysicalConstant> kPhysicalConstants = [
  PhysicalConstant('c', 'Speed of light', 299792458, 'm/s'),
  PhysicalConstant('h', 'Planck constant', 6.62607015e-34, 'J·s'),
  PhysicalConstant('e', 'Elementary charge', 1.602176634e-19, 'C'),
  PhysicalConstant('me', 'Electron mass', 9.109383713e-31, 'kg'),
  PhysicalConstant('mp', 'Proton mass', 1.67262192369e-27, 'kg'),
  PhysicalConstant('G', 'Gravitational constant', 6.67430e-11, 'N·m²/kg²'),
  PhysicalConstant('NA', 'Avogadro constant', 6.02214076e23, '1/mol'),
  PhysicalConstant('kB', 'Boltzmann constant', 1.380649e-23, 'J/K'),
  PhysicalConstant('R', 'Gas constant', 8.314462618, 'J/(mol·K)'),
  PhysicalConstant('ε0', 'Vacuum permittivity', 8.8541878128e-12, 'F/m'),
  PhysicalConstant('μ0', 'Vacuum permeability', 1.25663706212e-6, 'H/m'),
  PhysicalConstant('g', 'Standard gravity', 9.80665, 'm/s²'),
  PhysicalConstant('π', 'Pi', math.pi, ''),
  PhysicalConstant('e', 'Euler number', math.e, ''),
];

/// Unit conversion tables (spec §2.2-A: `3` SHIFT `convert`).
/// Each linear unit maps to its factor in the category base unit.
const Map<String, Map<String, double>> kLinearUnits = {
  'Length': {
    'm': 1,
    'km': 1000,
    'cm': 0.01,
    'mm': 0.001,
    'mile': 1609.344,
    'ft': 0.3048,
    'in': 0.0254,
    'yd': 0.9144,
  },
  'Mass': {
    'kg': 1,
    'g': 0.001,
    'lb': 0.45359237,
    'oz': 0.028349523125,
  },
  'Time': {
    's': 1,
    'min': 60,
    'h': 3600,
    'day': 86400,
  },
  'Energy': {
    'J': 1,
    'kJ': 1000,
    'cal': 4.184,
    'kcal': 4184,
    'eV': 1.602176634e-19,
  },
  'Pressure': {
    'Pa': 1,
    'bar': 100000,
    'atm': 101325,
    'psi': 6894.757293168,
  },
  'Data': {
    'B': 1,
    'KB': 1024,
    'MB': 1024 * 1024,
    'GB': 1024 * 1024 * 1024,
  },
};

String? unitCategoryOf(String unit) {
  for (final entry in kLinearUnits.entries) {
    if (entry.value.containsKey(unit)) return entry.key;
  }
  return null;
}

/// Converts [value] from unit [from] to unit [to], including the affine
/// temperature scales °C / °F / K. Throws [ArgumentError] for unknown or
/// cross-category pairs.
double convertUnit(double value, String from, String to) {
  const tempUnits = {'°C', '°F', 'K'};
  if (tempUnits.contains(from) && tempUnits.contains(to)) {
    final kelvin = switch (from) {
      '°C' => value + 273.15,
      '°F' => (value - 32) * 5 / 9 + 273.15,
      _ => value,
    };
    return switch (to) {
      '°C' => kelvin - 273.15,
      '°F' => (kelvin - 273.15) * 9 / 5 + 32,
      _ => kelvin,
    };
  }
  final category = unitCategoryOf(from);
  if (category == null || unitCategoryOf(to) != category) {
    throw ArgumentError('Incompatible units: $from → $to');
  }
  final table = kLinearUnits[category]!;
  return value * table[from]! / table[to]!;
}

/// All units in [category] (or temperature units when category is
/// `Temperature`).
List<String> unitsInCategory(String category) {
  if (category == 'Temperature') return ['°C', '°F', 'K'];
  return kLinearUnits[category]?.keys.toList() ?? const [];
}
