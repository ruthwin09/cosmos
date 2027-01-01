part of 'main.dart';

class PartnerDesk extends StatefulWidget {
  const PartnerDesk({
    super.key,
    required this.api,
    required this.profile,
    required this.onExit,
  });
  final StoreApi api;
  final RowData profile;
  final Future<void> Function() onExit;
  @override
  State<PartnerDesk> createState() => _PartnerDeskState();
}

class _PartnerDeskState extends State<PartnerDesk> {
  static const names = ['Deliveries', 'Cash', 'History'];
  static const filters = ['&delivery=active', '&cash=Collected', ''];
  List<RowData> rows = [];
  int tab = 0, page = 0, revision = 0;
  bool busy = false, submitting = false, loading = true;
  String error = '';
  late final Timer poll;
  @override
  void initState() {
    super.initState();
    fetchOrders();
    poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!busy &&
          !loading &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)
        fetchOrders();
    });
  }

  @override
  void dispose() {
    poll.cancel();
    super.dispose();
  }

  String describe(Object e) => e.toString().replaceFirst('Exception: ', '');
  Future<void> fetchOrders() async {
    final id = ++revision;
    try {
      final data = await widget.api.request('orders?page=$page${filters[tab]}');
      if (!mounted || revision != id) return;
      setState(() {
        rows = List<RowData>.from(data);
        loading = false;
        error = '';
      });
    } catch (e) {
      if (mounted && revision == id)
        setState(() {
          rows = [];
          loading = false;
          error = describe(e);
        });
    }
  }

  void select(int next, [int n = 0]) {
    if (busy) return;
    setState(() {
      tab = next;
      page = n;
      loading = true;
      error = '';
      rows = [];
    });
    fetchOrders();
  }

  Future<void> open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this link.')),
      );
  }

  Future<void> change(RowData order, String status) async {
    if (busy) return;
    final complete = status == 'Delivered', failed = status == 'Failed';
    String value = '';
    bool accepted = false;
    final title = switch (status) {
      'Delivered' => 'Confirm delivery',
      'Failed' => 'Return to store',
      'On the way' => 'Confirm pickup',
      _ => 'Mark arriving soon',
    };
    setState(() => busy = true);
    revision++;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) {
            final ready = complete
                ? accepted && RegExp(r'^\d{6}$').hasMatch(value)
                : failed
                ? accepted && value.isNotEmpty
                : true;
            return AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(order['_id'], style: const TextStyle(fontSize: 12)),
                    if (complete || failed) ...[
                      const SizedBox(height: 14),
                      TextField(
                        keyboardType: complete
                            ? TextInputType.number
                            : TextInputType.text,
                        maxLength: complete ? 6 : 160,
                        decoration: InputDecoration(
                          labelText: complete
                              ? 'Customer delivery code'
                              : 'Reason for return',
                        ),
                        onChanged: (v) => update(() => value = v.trim()),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: accepted,
                        onChanged: (b) => update(() => accepted = b == true),
                        title: Text(
                          complete
                              ? order["payment"] == "Paid"
                                    ? "Prepaid - no cash collected"
                                    : "I collected ${money(order['total'])} in cash"
                              : 'I returned the items to the store',
                        ),
                      ),
                    ] else
                      Text(
                        status == 'On the way'
                            ? 'Have you collected the items from the store?'
                            : 'Tell the customer you are almost there?',
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: ready ? () => Navigator.pop(ctx, true) : null,
                  child: Text(complete ? 'Verify and finish' : 'Confirm'),
                ),
              ],
            );
          },
        ),
      );
      if (ok != true || !mounted) return;
      setState(() => submitting = true);
      await widget.api.request("orders/${order['_id']}", {
        'status': status,
        if (complete) ...{'otp': value, 'collected': true},
        if (failed) 'note': value,
      });
      if (!mounted) return;
      if (complete) deliverySuccess(context,rider:true);
      await fetchOrders();
      if (mounted && !complete)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failed
                  ? 'Return recorded'
                  : 'Customer status updated',
            ),
          ),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(describe(e))));
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          submitting = false;
        });
    }
  }

  Widget deliveryCard(RowData order) {
    final a = order['address'], s = order['status'];
    final active = ['Assigned', 'On the way', 'Arriving soon'].contains(s);
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xffefdee5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              order['_id'],
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text(
                  s,
                  style: const TextStyle(
                    color: rose,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  money(order['total']),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            if (active && a != null) ...[
              const Divider(height: 24),
              Text(
                a['name'],
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SelectableText("${a['street']}, ${a['pin']}"),
              if ((a['note'] ?? '').isNotEmpty) Text("Note: ${a['note']}"),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => open(Uri.parse("tel:${a['phone']}")),
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Call'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => open(
                      Uri.https('www.google.com', '/maps/dir/', {
                        'api': '1',
                        'destination': a['gps'] != null
                            ? "${a['gps']['lat']},${a['gps']['lng']}"
                            : "${a['street']}, Davangere, Karnataka ${a['pin']}, India",
                        'travelmode': 'driving',
                      }),
                    ),
                    icon: const Icon(Icons.near_me_outlined),
                    label: Text(
                      a['gps'] == null ? 'Approx. address' : 'Navigate',
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: 22),
            for (final p in order['items'])
              Text("${p['qty']} × ${p['name']} · ${p['variant']}"),
            const SizedBox(height: 12),
            Text(
              order["payment"] == "Paid"
                  ? "UPI paid - do not collect cash"
                  : active
                  ? "Collect ${money(order['total'])} on delivery"
                  : "Cash · ${order['cash']}",
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (active && tab == 0) ...[
              const SizedBox(height: 12),
              if (s == 'Assigned')
                FilledButton(
                  onPressed: () => change(order, 'On the way'),
                  child: const Text('Picked up · Start delivery'),
                ),
              if (s == 'On the way')
                OutlinedButton(
                  onPressed: () => change(order, 'Arriving soon'),
                  child: const Text('Arriving soon'),
                ),
              if (s != 'Assigned')
                FilledButton(
                  onPressed: () => change(order, 'Delivered'),
                  child: const Text('Verify delivery code'),
                ),
              TextButton(
                onPressed: () => change(order, 'Failed'),
                child: const Text('Report returned items'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = rows.fold<int>(0, (v, o) => v + (o['total'] as int));
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'COSMOS  /  Rider',
          style: TextStyle(
            fontFamily: 'serif',
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: busy ? null : fetchOrders,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await widget.onExit();
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: busy,
          child: RefreshIndicator(
            onRefresh: fetchOrders,
            child: ListView(
              padding: const EdgeInsets.all(16),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xff451127), rose],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.profile['name'],
                        style: const TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        [
                          'My deliveries',
                          'Cash to hand over',
                          'Order history',
                        ][tab],
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'serif',
                          fontSize: 26,
                        ),
                      ),
                      if (tab == 1)
                        Text(
                          '${money(total)} on this page · Store confirms receipt',
                          style: const TextStyle(color: Colors.white),
                        ),
                    ],
                  ),
                ),
                if (loading || submitting) const LinearProgressIndicator(),
                if (error.isNotEmpty)
                  Text(error, style: const TextStyle(color: rose)),
                if (rows.isEmpty && !loading && error.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Text(
                      [
                        'No assigned deliveries. Pull down to refresh.',
                        'No pending cash handovers.',
                        'No orders on this page.',
                      ][tab],
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final o in rows) deliveryCard(o),
                if (page > 0 || rows.length == 50)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: page == 0
                            ? null
                            : () => select(tab, page - 1),
                        child: const Text('Previous'),
                      ),
                      TextButton(
                        onPressed: rows.length < 50
                            ? null
                            : () => select(tab, page + 1),
                        child: const Text('Next'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: select,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.delivery_dining),
            label: 'Deliveries',
          ),
          NavigationDestination(
            icon: Icon(Icons.payments_outlined),
            label: 'Cash',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}
