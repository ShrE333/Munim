import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/scheduler.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'customer_detail_screen.dart';

class AddUdhaarScreen extends StatefulWidget {
  const AddUdhaarScreen({super.key});

  @override
  State<AddUdhaarScreen> createState() => _AddUdhaarScreenState();
}

class _AddUdhaarScreenState extends State<AddUdhaarScreen> {
  final _amount = TextEditingController();
  final _items = TextEditingController();
  final _newName = TextEditingController();
  final _newPhone = TextEditingController();

  Customer? _selected;
  bool _newCustomer = false;
  bool _saving = false;

  /// Minted once per submission and reused on retry, so a timeout followed by
  /// a retry cannot record the same udhaar twice.
  String? _saveKey;
  String _language = 'Marathi';
  int _payday = 1;
  DateTime? _due;

  @override
  void dispose() {
    _amount.dispose();
    _items.dispose();
    _newName.dispose();
    _newPhone.dispose();
    super.dispose();
  }

  double get _amt => double.tryParse(_amount.text) ?? 0;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final due = _due ??
        (_selected != null
            ? Scheduler.nextPayday(_selected!, DateTime.now())
            : DateTime.now().add(const Duration(days: 15)));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('New udhaar entry')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          const Text('Who is taking the credit?',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink)),
          const SizedBox(height: 11),
          if (!_newCustomer) ...[
            PCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<Customer>(
                  isExpanded: true,
                  value: _selected,
                  hint: const Text('Select a customer',
                      style: TextStyle(fontSize: 14, color: AppColors.inkFaint)),
                  items: s.customers
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: Row(
                              children: [
                                Initials(c.name, size: 30),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(c.name,
                                      style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600)),
                                ),
                                if (c.outstanding > 0)
                                  Text(money0.format(c.outstanding),
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: udhaarColor(c))),
                              ],
                            ),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() {
                    _selected = v;
                    _due = null;
                  }),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => setState(() => _newCustomer = true),
              icon: const Icon(Icons.person_add_alt_rounded, size: 17),
              label: const Text('Add a new customer instead'),
            ),
          ] else ...[
            TextField(
              controller: _newName,
              decoration: const InputDecoration(hintText: 'Customer name'),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 11),
            TextField(
              controller: _newPhone,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  hintText: 'Mobile number', counterText: '', prefixText: '+91  '),
            ),
            const SizedBox(height: 11),
            Row(
              children: [
                Expanded(
                  child: PCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _language,
                        items: const ['Marathi', 'Hindi', 'English']
                            .map((l) => DropdownMenuItem(
                                value: l,
                                child: Text(l, style: const TextStyle(fontSize: 14))))
                            .toList(),
                        onChanged: (v) => setState(() => _language = v!),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: _payday,
                        items: [1, 5, 7, 10, 15, 25, 30]
                            .map((d) => DropdownMenuItem(
                                value: d,
                                child: Text('Payday: $d',
                                    style: const TextStyle(fontSize: 14))))
                            .toList(),
                        onChanged: (v) => setState(() => _payday = v!),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Payday is how Munim knows when a reminder will actually get paid.',
              style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft, height: 1.4),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => setState(() => _newCustomer = false),
              icon: const Icon(Icons.arrow_back_rounded, size: 17),
              label: const Text('Pick an existing customer'),
            ),
          ],
          const SizedBox(height: 22),
          const Text('How much?',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink)),
          const SizedBox(height: 11),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.ink),
            decoration: const InputDecoration(prefixText: '₹ ', hintText: '0'),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 8,
            children: [500, 1000, 2000, 5000]
                .map((v) => ActionChip(
                      label: Text('₹$v'),
                      onPressed: () => setState(() => _amount.text = '$v'),
                    ))
                .toList(),
          ),
          const SizedBox(height: 22),
          const Text('For what?',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink)),
          const SizedBox(height: 11),
          TextField(
            controller: _items,
            decoration: const InputDecoration(
                hintText: 'e.g. Rice 10kg, dal 2kg, oil 1L'),
            maxLines: 2,
          ),
          const SizedBox(height: 22),
          const Text('Due date',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink)),
          const SizedBox(height: 11),
          PCard(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: due,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 120)),
              );
              if (picked != null) setState(() => _due = picked);
            },
            child: Row(
              children: [
                const Icon(Icons.event_rounded, size: 19, color: AppColors.navy),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(DateFormat('EEEE, d MMMM').format(due),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink)),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.inkFaint),
              ],
            ),
          ),
          if (_selected != null && _due == null) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.skyTint,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MunimAvatar(size: 24, active: false),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Munim set this to ${_selected!.name.split(' ').first}\'s next payday — '
                      'the day they are most likely to be able to pay.',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.ink, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 26),
          ElevatedButton.icon(
            onPressed: (_canSave && !_saving) ? () => _save(s, due) : null,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                : const Icon(Icons.qr_code_2_rounded, size: 19),
            label: const Text('Save and show Udhaar QR'),
          ),
          const SizedBox(height: 10),
          const Text(
            'The customer scans the QR once to confirm. That two-sided record is what '
            'lets Munim follow up later without any argument over the amount.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft, height: 1.5),
          ),
        ],
      ),
    );
  }

  bool get _canSave {
    if (_amt <= 0) return false;
    if (_newCustomer) {
      return _newName.text.trim().isNotEmpty && _newPhone.text.length == 10;
    }
    return _selected != null;
  }

  Future<void> _save(AppState s, DateTime due) async {
    setState(() => _saving = true);

    final id = _newCustomer
        ? s.addCustomer(
            name: _newName.text.trim(),
            phone: _newPhone.text,
            language: _language,
            payday: _payday,
          )
        : _selected!.id;

    final items =
        _items.text.trim().isEmpty ? 'Store purchase' : _items.text.trim();

    // The entry goes in unconfirmed on purpose. An unconfirmed overdue entry
    // is never called about, so the customer's own scan is what unlocks
    // follow-up — which is the whole point of the two-sided khata.
    _saveKey ??= ApiClient.newIdempotencyKey();
    final msg = await s.addUdhaarEntry(
      customerId: id,
      amount: _amt,
      items: items,
      dueDate: due,
      idempotencyKey: _saveKey!,
    );

    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveKey = null;
    });

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: id)),
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}
