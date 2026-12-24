import 'package:material_ui/material_ui.dart';

import '../models/calendar_event.dart';
import '../models/flight_code.dart';

class EventEditorSheet extends StatefulWidget {
  final DateTime date;
  final CalendarEvent? initialEvent;
  final List<FlightCode> availableCodes;

  const EventEditorSheet({
    super.key,
    required this.date,
    required this.availableCodes,
    this.initialEvent,
  });

  @override
  State<EventEditorSheet> createState() => _EventEditorSheetState();
}

class _EventEditorSheetState extends State<EventEditorSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _codeCtrl;
  late final TextEditingController _airlineCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _originCtrl;
  late final TextEditingController _originTerminalCtrl;
  late final TextEditingController _originGateCtrl;
  late final TextEditingController _destCtrl;
  late final TextEditingController _destTerminalCtrl;
  late final TextEditingController _destGateCtrl;
  late final TextEditingController _startTimeCtrl;
  late final TextEditingController _endTimeCtrl;
  late final TextEditingController _durationCtrl;
  late final TextEditingController _notesCtrl;
  late bool _isAllDay;

  @override
  void initState() {
    super.initState();
    final e = widget.initialEvent;
    _codeCtrl = TextEditingController(text: e?.code ?? '');
    _airlineCtrl = TextEditingController(text: e?.airline ?? '');
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _originCtrl = TextEditingController(text: e?.origin ?? '');
    _originTerminalCtrl = TextEditingController(text: e?.originTerminal ?? '');
    _originGateCtrl = TextEditingController(text: e?.originGate ?? '');
    _destCtrl = TextEditingController(text: e?.destination ?? '');
    _destTerminalCtrl =
        TextEditingController(text: e?.destinationTerminal ?? '');
    _destGateCtrl = TextEditingController(text: e?.destinationGate ?? '');
    _startTimeCtrl = TextEditingController(text: e?.startTime ?? '');
    _endTimeCtrl = TextEditingController(text: e?.endTime ?? '');
    _durationCtrl = TextEditingController(text: e?.duration ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _isAllDay = e?.isAllDay ?? false;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _airlineCtrl.dispose();
    _titleCtrl.dispose();
    _originCtrl.dispose();
    _originTerminalCtrl.dispose();
    _originGateCtrl.dispose();
    _destCtrl.dispose();
    _destTerminalCtrl.dispose();
    _destGateCtrl.dispose();
    _startTimeCtrl.dispose();
    _endTimeCtrl.dispose();
    _durationCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _applyTemplate(FlightCode code) {
    setState(() {
      _codeCtrl.text = code.normalizedCode;
      _airlineCtrl.text = code.airline;
      _titleCtrl.text = code.title;
      _originCtrl.text = code.origin;
      _originTerminalCtrl.text = code.originTerminal;
      _originGateCtrl.text = code.originGate;
      _destCtrl.text = code.destination;
      _destTerminalCtrl.text = code.destinationTerminal;
      _destGateCtrl.text = code.destinationGate;
      _startTimeCtrl.text = code.startTime;
      _endTimeCtrl.text = code.endTime;
      _durationCtrl.text = code.duration;
      _isAllDay = code.isAllDay;
      _notesCtrl.text = code.notes;
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final result = CalendarEvent(
      id: widget.initialEvent?.id,
      dateKey: CalendarEvent.formatDateKey(widget.date),
      code: _codeCtrl.text.trim().toUpperCase(),
      airline: _airlineCtrl.text.trim(),
      title: _titleCtrl.text.trim(),
      origin: _originCtrl.text.trim().toUpperCase(),
      originTerminal: _originTerminalCtrl.text.trim(),
      originGate: _originGateCtrl.text.trim().toUpperCase(),
      destination: _destCtrl.text.trim().toUpperCase(),
      destinationTerminal: _destTerminalCtrl.text.trim(),
      destinationGate: _destGateCtrl.text.trim().toUpperCase(),
      startTime: _isAllDay ? '' : _startTimeCtrl.text.trim(),
      endTime: _isAllDay ? '' : _endTimeCtrl.text.trim(),
      duration: _isAllDay ? '' : _durationCtrl.text.trim(),
      isAllDay: _isAllDay,
      notes: _notesCtrl.text.trim(),
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initialEvent != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final dateLabel =
        '${widget.date.year}/${widget.date.month.toString().padLeft(2, '0')}/${widget.date.day.toString().padLeft(2, '0')}';

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.88,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          builder: (context, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEdit ? '編輯當日行程' : '新增當日行程',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            dateLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Form(
                  key: _formKey,
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (widget.availableCodes.isNotEmpty) ...[
                        Text(
                          '快速套用代碼',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: widget.availableCodes.map((code) {
                            return ActionChip(
                              label: Text(code.normalizedCode),
                              avatar: Icon(
                                code.isAllDay
                                    ? Icons.beach_access
                                    : Icons.flight_takeoff,
                                size: 16,
                              ),
                              onPressed: () => _applyTemplate(code),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _codeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: '代碼 *',
                                hintText: 'JX800 / OFF',
                                border: OutlineInputBorder(),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? '請輸入代碼'
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _airlineCtrl,
                              decoration: const InputDecoration(
                                labelText: '航空公司',
                                hintText: '星宇航空',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _titleCtrl,
                        decoration: const InputDecoration(
                          labelText: '行程標題 *',
                          hintText: '星宇航空 JX 800 (TPE ➔ NRT)',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? '請輸入行程標題'
                            : null,
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('全天行程'),
                        value: _isAllDay,
                        onChanged: (val) => setState(() => _isAllDay = val),
                      ),
                      if (!_isAllDay) ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _startTimeCtrl,
                                decoration: const InputDecoration(
                                  labelText: '起飛 / 開始時間',
                                  hintText: '08:25',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _endTimeCtrl,
                                decoration: const InputDecoration(
                                  labelText: '抵達 / 結束時間',
                                  hintText: '12:35',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _durationCtrl,
                          decoration: const InputDecoration(
                            labelText: '飛行時長',
                            hintText: '3小時10分鐘',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _originCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: '出發地',
                                hintText: 'TPE',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _originTerminalCtrl,
                              decoration: const InputDecoration(
                                labelText: '航廈',
                                hintText: '1',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _originGateCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: '登機門',
                                hintText: 'A5',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _destCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: '目的地',
                                hintText: 'NRT',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _destTerminalCtrl,
                              decoration: const InputDecoration(
                                labelText: '航廈',
                                hintText: '2',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _destGateCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: '登機門',
                                hintText: '75',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _notesCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: '備註',
                          hintText: '補充資訊、機型等',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: _submit,
                        icon: const Icon(Icons.check),
                        label: Text(isEdit ? '儲存行程' : '加入行事曆'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        ),
      ),
    );
  }
}
