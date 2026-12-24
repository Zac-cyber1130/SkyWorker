import 'package:material_ui/material_ui.dart';

import '../models/flight_code.dart';

class FlightCodeEditorSheet extends StatefulWidget {
  final FlightCode? initialCode;
  final String? prefilledCodeName;

  const FlightCodeEditorSheet({
    super.key,
    this.initialCode,
    this.prefilledCodeName,
  });

  @override
  State<FlightCodeEditorSheet> createState() => _FlightCodeEditorSheetState();
}

class _FlightCodeEditorSheetState extends State<FlightCodeEditorSheet> {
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
    final item = widget.initialCode;
    _codeCtrl = TextEditingController(
      text: item?.code ?? widget.prefilledCodeName ?? '',
    );
    _airlineCtrl = TextEditingController(text: item?.airline ?? '');
    _titleCtrl = TextEditingController(text: item?.title ?? '');
    _originCtrl = TextEditingController(text: item?.origin ?? '');
    _originTerminalCtrl =
        TextEditingController(text: item?.originTerminal ?? '');
    _originGateCtrl = TextEditingController(text: item?.originGate ?? '');
    _destCtrl = TextEditingController(text: item?.destination ?? '');
    _destTerminalCtrl =
        TextEditingController(text: item?.destinationTerminal ?? '');
    _destGateCtrl = TextEditingController(text: item?.destinationGate ?? '');
    _startTimeCtrl = TextEditingController(text: item?.startTime ?? '');
    _endTimeCtrl = TextEditingController(text: item?.endTime ?? '');
    _durationCtrl = TextEditingController(text: item?.duration ?? '');
    _notesCtrl = TextEditingController(text: item?.notes ?? '');
    _isAllDay = item?.isAllDay ?? false;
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

  Future<void> _pickTime(TextEditingController controller) async {
    TimeOfDay initial = const TimeOfDay(hour: 8, minute: 0);
    final parts = controller.text.split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null) {
        initial = TimeOfDay(hour: h, minute: m);
      }
    }

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked != null) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() {
        controller.text = '$hh:$mm';
      });
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final result = FlightCode(
      id: widget.initialCode?.id,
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
    final isEdit = widget.initialCode != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
                      child: Text(
                        isEdit ? '編輯代碼' : '新增代碼',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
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
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _codeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: '代碼名稱 *',
                                hintText: '例如：JX800、OFF',
                                border: OutlineInputBorder(),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? '請輸入代碼名稱'
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _airlineCtrl,
                              decoration: const InputDecoration(
                                labelText: '航空公司 / 單位',
                                hintText: '例如：星宇航空',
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
                          hintText: '例如：星宇航空 JX 800 (TPE ➔ NRT)',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? '請輸入行程標題'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          '全天行程',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        value: _isAllDay,
                        onChanged: (val) => setState(() => _isAllDay = val),
                      ),
                      if (!_isAllDay) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _startTimeCtrl,
                                decoration: InputDecoration(
                                  labelText: '起始時間',
                                  hintText: '08:25',
                                  border: const OutlineInputBorder(),
                                  suffixIcon: IconButton(
                                    icon: const Icon(Icons.access_time),
                                    onPressed: () => _pickTime(_startTimeCtrl),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _endTimeCtrl,
                                decoration: InputDecoration(
                                  labelText: '結束時間',
                                  hintText: '12:35',
                                  border: const OutlineInputBorder(),
                                  suffixIcon: IconButton(
                                    icon: const Icon(Icons.access_time),
                                    onPressed: () => _pickTime(_endTimeCtrl),
                                  ),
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
                            hintText: '例如：3小時10分鐘',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        '出發地與航廈 / 登機門',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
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
                      Text(
                        '目的地與航廈 / 登機門',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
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
                          labelText: '備註 / 補充資訊',
                          hintText: '例如：臺北市飛往東京都、A350-900 機型等',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: _submit,
                        icon: const Icon(Icons.save),
                        label: Text(isEdit ? '儲存變更' : '新增代碼'),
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
