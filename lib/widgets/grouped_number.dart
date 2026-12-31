/// [value] with its thousands set apart: `6,236`.
///
/// The app writes its interface in English only, so this is English grouping
/// and not a locale's.
String grouped(int value) =>
    '$value'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (Match _) => ',');
