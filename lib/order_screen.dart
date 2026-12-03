import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'core.dart';

class OrderScreen extends StatefulWidget {
  final int id;
  const OrderScreen({super.key, required this.id});

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Map<String, dynamic>? o;
  String? error;
  bool updating = false;
  final Set<int> packed = {}; // items ticked while picking

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = toMap(await Api.get('order', {'id': widget.id}));
      if (mounted) {
        setState(() {
          o = d;
          error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  String _buttonText(String next) {
    switch (next) {
      case 'picked':
        return 'Picked up from store';
      case 'on_the_way':
        return 'Start delivery';
      case 'delivered':
        return 'Mark as delivered';
    }
    return next;
  }

  IconData _buttonIcon(String next) {
    switch (next) {
      case 'picked':
        return Icons.shopping_bag_outlined;
      case 'on_the_way':
        return Icons.two_wheeler;
      case 'delivered':
        return Icons.check_circle_outline;
    }
    return Icons.arrow_forward;
  }

  Future<void> _next(Map<String, dynamic> d) async {
    final next = toS(d['next_status']);
    if (next.isEmpty) return;

    if (next == 'delivered') {
      final cash = toD(d['collect_cash']);
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Order delivered?'),
          content: Text(cash > 0
              ? 'Did you collect ${money(cash)} cash from the customer?'
              : 'Confirm that the customer received the order.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Not yet')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(cash > 0 ? 'Yes, cash collected' : 'Yes, delivered')),
          ],
        ),
      );
      if (yes != true) return;
    }

    setState(() => updating = true);
    try {
      Position? pos;
      try {
        pos = await Geolocator.getLastKnownPosition();
      } catch (_) {}
      await Api.post('update_status', {
        'id': widget.id,
        'status': next,
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
      });
      if (!mounted) return;
      if (next == 'delivered') {
        showMsg(context, '✅ Delivered! Great job.');
        Navigator.pop(context);
        return;
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        showMsg(context, e.message);
        _load();
      }
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = o;
    return Scaffold(
      appBar: AppBar(
          title: Text(d == null ? 'Order' : '#${toS(d['order_no'])}')),
      body: d == null
          ? (error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: () {
                            setState(() => error = null);
                            _load();
                          },
                          child: const Text('Try again')),
                    ],
                  ),
                )
              : const Center(child: CircularProgressIndicator()))
          : RefreshIndicator(onRefresh: _load, child: _body(d)),
      bottomNavigationBar: d == null ? null : _bottom(d),
    );
  }

  Widget? _bottom(Map<String, dynamic> d) {
    final next = toS(d['next_status']);
    if (next.isEmpty) return null;
    final color = next == 'delivered' ? Colors.green.shade700 : null;
    return SafeArea(
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          height: 58,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: color),
            onPressed: updating ? null : () => _next(d),
            icon: updating
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.5, color: Colors.white))
                : Icon(_buttonIcon(next)),
            label: Text(_buttonText(next),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
        ),
      ),
    );
  }

  Widget _card(Widget child) => Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      );

  Widget _body(Map<String, dynamic> d) {
    final status = toS(d['status']);
    final phone = toS(d['customer_phone']);
    final lat = toD(d['lat']);
    final lng = toD(d['lng']);
    final cash = toD(d['collect_cash']);
    final items = toList(d['items']).map(toMap).toList();
    final green = Theme.of(context).colorScheme.primary;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (status == 'cancelled')
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12)),
            child: const Text('❌ This order was cancelled by the store.',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),

        // Status + cash
        _card(Row(
          children: [
            StatusPill(status: status, text: toS(d['status_text'])),
            const Spacer(),
            if (cash > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(10)),
                child: Text('💵 Collect ${money(cash)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
              )
            else
              Text('Paid ✓',
                  style: TextStyle(color: green, fontWeight: FontWeight.bold)),
          ],
        )),

        // Customer
        _card(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.person),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(toS(d['customer_name']),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(toS(d['address']), style: const TextStyle(fontSize: 15)),
            if (toS(d['note']).isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8)),
                child: Text('📝 ${toS(d['note'])}'),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openUrl(context, 'tel:+$phone'),
                    icon: const Icon(Icons.call),
                    label: const Text('Call'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        openUrl(context, 'https://wa.me/${digits(phone)}'),
                    icon: const Icon(Icons.chat),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.blue.shade700),
                onPressed: (lat == 0 && lng == 0)
                    ? null
                    : () => openUrl(context,
                        'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving'),
                icon: const Icon(Icons.navigation),
                label: const Text('Navigate with Google Maps',
                    style: TextStyle(fontSize: 15)),
              ),
            ),
          ],
        )),

        // Items checklist
        _card(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Items (${items.length})',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                const Spacer(),
                if (status == 'assigned')
                  Text('${packed.length}/${items.length} packed',
                      style: TextStyle(color: Colors.grey.shade600)),
              ],
            ),
            const SizedBox(height: 6),
            ...List.generate(items.length, (i) {
              final it = items[i];
              final done = packed.contains(i);
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: done,
                onChanged: status == 'assigned'
                    ? (v) => setState(() {
                          if (v == true) {
                            packed.add(i);
                          } else {
                            packed.remove(i);
                          }
                        })
                    : null,
                title: Text('${toS(it['name'])}  ×${toI(it['qty'])}',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: done ? TextDecoration.lineThrough : null)),
                subtitle: Text(toS(it['unit'])),
                secondary: Text(money(toD(it['price']) * toI(it['qty']))),
              );
            }),
            const Divider(),
            _row('Subtotal', money(toD(d['subtotal']))),
            _row('Delivery fee', money(toD(d['delivery_fee']))),
            _row('Total', money(toD(d['total'])), bold: true),
          ],
        )),
        Text('Ordered: ${fmtDate(toS(d['created_at']))}',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _row(String a, String b, {bool bold = false}) {
    final s = TextStyle(
        fontSize: bold ? 17 : 14,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [Expanded(child: Text(a, style: s)), Text(b, style: s)],
      ),
    );
  }
}
