/// Short Indian-style amounts for chart and calendar labels.
String compactRupees(int paise) {
  final rupees = paise.abs() / 100;
  final sign = paise < 0 ? '-' : '';
  String trim(double value) => value >= 10
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1).replaceAll('.0', '');
  if (rupees >= 10000000) return '$sign₹${trim(rupees / 10000000)}Cr';
  if (rupees >= 100000) return '$sign₹${trim(rupees / 100000)}L';
  if (rupees >= 1000) return '$sign₹${trim(rupees / 1000)}K';
  return '$sign₹${rupees.toStringAsFixed(0)}';
}
