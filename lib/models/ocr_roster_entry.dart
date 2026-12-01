import 'flight_code.dart';

class OcrRosterEntry {
  final String id;
  final DateTime date;
  final String rawCode;
  final FlightCode? matchedCode;
  final bool selected;

  const OcrRosterEntry({
    required this.id,
    required this.date,
    required this.rawCode,
    this.matchedCode,
    this.selected = true,
  });

  bool get isMatched => matchedCode != null;

  String get displayDate {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$m/$d';
  }

  OcrRosterEntry copyWith({
    String? id,
    DateTime? date,
    String? rawCode,
    FlightCode? matchedCode,
    bool clearMatchedCode = false,
    bool? selected,
  }) {
    return OcrRosterEntry(
      id: id ?? this.id,
      date: date ?? this.date,
      rawCode: rawCode ?? this.rawCode,
      matchedCode: clearMatchedCode ? null : (matchedCode ?? this.matchedCode),
      selected: selected ?? this.selected,
    );
  }
}
