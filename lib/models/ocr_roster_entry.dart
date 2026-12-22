import 'flight_code.dart';

class OcrRosterEntry {
  final String id;
  final DateTime date;
  final String rawCode;
  final FlightCode? matchedCode;
  final bool selected;
  final String pairingId;
  final String pairingStartDate;
  final String pairingEndDate;
  final String legTag;

  const OcrRosterEntry({
    required this.id,
    required this.date,
    required this.rawCode,
    this.matchedCode,
    this.selected = true,
    this.pairingId = '',
    this.pairingStartDate = '',
    this.pairingEndDate = '',
    this.legTag = '',
  });

  bool get isMatched => matchedCode != null;

  bool get hasPairing => pairingId.isNotEmpty;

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
    String? pairingId,
    String? pairingStartDate,
    String? pairingEndDate,
    String? legTag,
  }) {
    return OcrRosterEntry(
      id: id ?? this.id,
      date: date ?? this.date,
      rawCode: rawCode ?? this.rawCode,
      matchedCode: clearMatchedCode ? null : (matchedCode ?? this.matchedCode),
      selected: selected ?? this.selected,
      pairingId: pairingId ?? this.pairingId,
      pairingStartDate: pairingStartDate ?? this.pairingStartDate,
      pairingEndDate: pairingEndDate ?? this.pairingEndDate,
      legTag: legTag ?? this.legTag,
    );
  }
}
