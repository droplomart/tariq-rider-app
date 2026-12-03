import 'package:flutter/material.dart';

import 'core.dart';
import 'order_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> list = [];
  int page = 1;
  bool hasMore = false;
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (loading) return;
    if (reset) page = 1;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final d = toMap(await Api.get('history', {'page': page}));
      if (!mounted) return;
      setState(() {
        if (reset) list = [];
        list.addAll(toList(d['items']).map(toMap));
        hasMore = d['has_more'] == true;
        page++;
        loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          error = e.message;
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (list.isEmpty && loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (list.isEmpty && error != null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => _load(reset: true),
                child: const Text('Try again')),
          ],
        ),
      );
    } else if (list.isEmpty) {
      body = Center(
        child: Text('No deliveries yet',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 16)),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            ...list.map((o) {
              final status = toS(o['status']);
              final time = toS(o['delivered_at']).isNotEmpty
                  ? toS(o['delivered_at'])
                  : toS(o['created_at']);
              return Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => OrderScreen(id: toI(o['id']))),
                  ),
                  title: Text('#${toS(o['order_no'])}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${toS(o['customer_name'])}\n${fmtDate(time)}'),
                  isThreeLine: true,
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(money(toD(o['total'])),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      StatusPill(status: status, text: toS(o['status_text'])),
                    ],
                  ),
                ),
              );
            }),
            if (hasMore)
              TextButton(
                onPressed: loading ? null : () => _load(),
                child: Text(loading ? 'Loading...' : 'Load more'),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Delivery history')),
      body: body,
    );
  }
}
