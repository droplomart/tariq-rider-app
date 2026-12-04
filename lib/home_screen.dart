import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'core.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'order_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic>? dash;
  String? error;
  bool online = false;
  bool toggling = false;
  bool sending = false;
  int lastNew = 0;
  int lastAvailable = 0;
  int? accepting;
  Timer? locTimer;
  Timer? refreshTimer;

  // Background location (keeps working when the app is minimized / screen off)
  StreamSubscription<Position>? posSub;
  Position? lastPos;

  @override
  void initState() {
    super.initState();
    _load();
    // Refresh the list every 20 seconds
    refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _stopTracking();
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _alert(String msg) async {
    for (var i = 0; i < 3; i++) {
      HapticFeedback.vibrate();
      await Future.delayed(const Duration(milliseconds: 400));
    }
    if (mounted) showMsg(context, msg);
  }

  Future<void> _load() async {
    try {
      final d = toMap(await Api.get('dashboard'));
      currency = toS(d['currency']).isEmpty ? 'AED' : toS(d['currency']);
      final isOn = toMap(d['rider'])['is_online'] == true;
      final available = toList(d['available_orders']).length;

      if (available > lastAvailable && dash != null) {
        _alert('🛒 New order available! Tap ACCEPT to take it.');
      }
      lastAvailable = available;

      if (!mounted) return;
      setState(() {
        dash = d;
        error = null;
        online = isOn;
      });
      if (isOn && locTimer == null) _startTracking();
      if (!isOn) _stopTracking();
    } on ApiException catch (e) {
      if (mounted && dash == null) setState(() => error = e.message);
    }
  }

  // ---------- Location ----------

  Future<bool> _locationReady() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (mounted) showMsg(context, 'Please turn on location (GPS)');
      return false;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      if (mounted) {
        showMsg(context, 'Location permission is required to go online');
      }
      return false;
    }
    return true;
  }

  Future<Position?> _position() async {
    if (!await _locationReady()) return null;
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (_) {
      return await Geolocator.getLastKnownPosition();
    }
  }

  Future<void> _startTracking() async {
    if (posSub != null) return;
    locTimer?.cancel();
    // Send the latest position to the server every 15 seconds
    locTimer = Timer.periodic(const Duration(seconds: 15), (_) => _sendLocation());

    if (!await _locationReady()) return;

    // Location stream with a "foreground service" notification:
    // Android keeps it running when the app is in the background.
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
      intervalDuration: const Duration(seconds: 10),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'THG Rider — Online',
        notificationText: 'Sharing your location with the store',
        notificationChannelName: 'Rider location',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    posSub = Geolocator.getPositionStream(locationSettings: settings).listen(
      (p) => lastPos = p,
      onError: (_) {
        posSub?.cancel();
        posSub = null;
      },
    );
    _sendLocation();
  }

  void _stopTracking() {
    locTimer?.cancel();
    locTimer = null;
    posSub?.cancel(); // also removes the "Online" notification
    posSub = null;
    lastPos = null;
  }

  Future<void> _sendLocation() async {
    if (sending) return;
    sending = true;
    try {
      final pos = lastPos ?? await _position();
      if (pos == null) return;
      final d = toMap(await Api.post(
          'location', {'lat': pos.latitude, 'lng': pos.longitude}));

      // Order given to me by admin
      final n = toI(d['new_orders']);
      if (n > lastNew) {
        lastNew = n;
        _alert('🛵 A new order was assigned to you!');
        _load();
      } else {
        lastNew = n;
      }

      // New order waiting for a free rider
      final a = toI(d['available']);
      if (a > lastAvailable) {
        _load(); // _load() vibrates and shows the list
      } else if (a < lastAvailable) {
        _load(); // someone else took it, refresh list
      }
    } catch (_) {
      // ignore, will try again in 15 seconds
    } finally {
      sending = false;
    }
  }

  Future<void> _toggle(bool v) async {
    setState(() => toggling = true);
    try {
      if (v) {
        final pos = await _position();
        if (pos == null) return;
        await Api.post('set_online',
            {'online': 1, 'lat': pos.latitude, 'lng': pos.longitude});
        setState(() => online = true);
        lastPos = pos;
        await _startTracking();
      } else {
        await Api.post('set_online', {'online': 0});
        setState(() => online = false);
        _stopTracking();
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    } finally {
      if (mounted) setState(() => toggling = false);
    }
  }

  // ---------- Accept ----------

  Future<void> _accept(int id) async {
    setState(() => accepting = id);
    try {
      await Api.post('accept', {'id': id});
      if (!mounted) return;
      showMsg(context, '✅ Order is yours! Go to the store to pick it up.');
      await _load();
      if (!mounted) return;
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => OrderScreen(id: id)));
      _load();
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
      _load();
    } finally {
      if (mounted) setState(() => accepting = null);
    }
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Logout?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('No')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Logout')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await Api.post('logout');
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
      return;
    }
    _stopTracking();
    await Api.saveToken(null);
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  Future<void> _openOrder(int id) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => OrderScreen(id: id)));
    _load();
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final d = dash;
    final rider = toMap(d?['rider']);
    return Scaffold(
      appBar: AppBar(
        title: Text(rider.isEmpty ? 'Rider' : 'Hi, ${toS(rider['name'])}'),
        actions: [
          IconButton(
            tooltip: 'History',
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const HistoryScreen())),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: d == null
          ? (error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!, textAlign: TextAlign.center),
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
    );
  }

  Widget _body(Map<String, dynamic> d) {
    final today = toMap(d['today']);
    final orders = toList(d['active_orders']).map(toMap).toList();
    final available = toList(d['available_orders']).map(toMap).toList();
    final onColor = online ? const Color(0xFF16A34A) : Colors.grey.shade600;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Online switch
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: onColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(online ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                  color: Colors.white, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(online ? 'You are ONLINE' : 'You are OFFLINE',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                        online
                            ? 'Sharing location • works with screen off'
                            : 'Go online to receive orders',
                        style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              toggling
                  ? const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 3))
                  : Transform.scale(
                      scale: 1.2,
                      child: Switch(
                        value: online,
                        onChanged: _toggle,
                        activeColor: Colors.white,
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Today stats
        Row(
          children: [
            Expanded(
              child: _stat(Icons.check_circle_outline, 'Delivered today',
                  '${toI(today['delivered'])}'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _stat(Icons.payments_outlined, 'Cash collected today',
                  money(toD(today['cash']))),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // My current order
        if (orders.isNotEmpty) ...[
          const Text('My order',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          ...orders.map(_orderCard),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: Text(
              'Deliver this order to get the next one.',
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
        ],

        // New orders anyone free can take
        if (online && orders.isEmpty) ...[
          Text('New orders (${available.length})',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          if (available.isEmpty)
            _emptyBox('No orders right now.\nNew orders will appear here.'),
          ...available.map(_availableCard),
        ],

        if (!online && orders.isEmpty)
          _emptyBox('You are offline.\nGo online to see new orders.'),
      ],
    );
  }

  Widget _emptyBox(String text) => Container(
        padding: const EdgeInsets.all(30),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 8),
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600)),
          ],
        ),
      );

  Widget _stat(IconData icon, String label, String value) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 8),
            Text(value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(label,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
          ],
        ),
      );

  // An order waiting for a rider
  Widget _availableCard(Map<String, dynamic> o) {
    final id = toI(o['id']);
    final cash = toD(o['collect_cash']);
    final busy = accepting == id;
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF16A34A), width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on, color: Colors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(toS(o['area']),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${toD(o['distance_km'])} km from store  •  ${toI(o['item_count'])} items  •  ${fmtDate(toS(o['created_at']))}',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(money(toD(o['total'])),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(width: 10),
                if (cash > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade100,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text('💵 Cash',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: accepting != null ? null : () => _accept(id),
                icon: busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Colors.white))
                    : const Icon(Icons.check_circle),
                label: const Text('ACCEPT ORDER',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // My own order
  Widget _orderCard(Map<String, dynamic> o) {
    final status = toS(o['status']);
    final cash = toD(o['collect_cash']);
    final isNew = status == 'assigned';
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
            color: isNew ? Colors.orange : Colors.transparent, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openOrder(toI(o['id'])),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('#${toS(o['order_no'])}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                  StatusPill(status: status, text: toS(o['status_text'])),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.person_outline, size: 18),
                  const SizedBox(width: 6),
                  Text(toS(o['customer_name'])),
                  const Spacer(),
                  Text('${toI(o['item_count'])} items',
                      style: TextStyle(color: Colors.grey.shade600)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_on_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(toS(o['address']),
                        maxLines: 3, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
              if (cash > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('💵 Collect cash: ${money(cash)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
              const SizedBox(height: 8),
              Text('Tap to open',
                  style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}
